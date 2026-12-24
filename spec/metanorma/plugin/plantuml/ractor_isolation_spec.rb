# frozen_string_literal: true

require "spec_helper"

# The plugin paths exercised inside worker Ractors. Each method is defined
# with `def` in a module body, so it is reachable from a Ractor that owns
# nothing but its arguments.
module PlantumlRactorProbe
  # Real per-compile objects, as the rest of the suite uses: a worker cannot
  # be handed an Asciidoctor node, and these carry exactly the attributes
  # the plugin reads.
  class ProbeDocument
    attr_reader :attributes

    def initialize(dir, extra = {})
      @attributes = {
        "docdir" => dir,
        "imagesdir" => "images",
        "plantuml-image-format" => "png",
      }.merge(extra)
    end

    def attr(key)
      @attributes[key]
    end
  end

  class ProbeParent
    attr_reader :document

    def initialize(document)
      @document = document
    end
  end

  def self.wrapper_available(_payload)
    Metanorma::Plugin::Plantuml::Wrapper.available?
  end

  def self.jvm_options(_payload)
    Metanorma::Plugin::Plantuml::Config.new.jvm_options
  end

  def self.supported_formats(_payload)
    Metanorma::Plugin::Plantuml::Wrapper::SUPPORTED_FORMATS
  end

  def self.default_format(_payload)
    Metanorma::Plugin::Plantuml::Wrapper::DEFAULT_FORMAT
  end

  def self.jar_path(_payload)
    Metanorma::Plugin::Plantuml::Wrapper.jar_path
  end

  def self.generate_png(diagram)
    Metanorma::Plugin::Plantuml::Wrapper.generate(diagram, format: "png")
  end

  def self.generate_broken_diagram(diagram)
    Metanorma::Plugin::Plantuml::Wrapper.generate(diagram, format: "png")
  end

  # The path the block processors take: a parent and a source, resolved
  # against the document's own directory.
  def self.backend_generate_file(payload)
    dir, diagram = payload
    document = ProbeDocument.new(dir, "docfile" => File.join(dir, "doc.adoc"))
    Metanorma::Plugin::Plantuml::Backend.generate_file(
      ProbeParent.new(document), diagram, format_override: "png"
    )
  end

  # Binds a Context with its own temp_dir, then generates without an
  # output_file: where the file lands shows whether the worker read its own
  # Context or some shared one.
  def self.generate_into_context_temp_dir(temp_dir)
    config = Metanorma::Plugin::Plantuml::Config.new
    config.temp_dir = temp_dir
    Metanorma::Plugin::Plantuml::Context.current =
      Metanorma::Plugin::Plantuml::Context.new(config)

    Metanorma::Plugin::Plantuml::Wrapper.generate(DIAGRAM, format: "png")
  end

  # Resolves the extracted filename inside the worker: pure string work, but
  # it reads the same constants the processors read.
  def self.extract_filename(diagram)
    Metanorma::Plugin::Plantuml::FilenameResolver.extract(diagram)
  end

  DIAGRAM = <<~PUML
    @startuml
    alice -> bob: hello from a worker Ractor
    @enduml
  PUML

  BROKEN_DIAGRAM = <<~PUML
    @startuml
    alice -> bob: never ended
  PUML

  PNG_SIGNATURE = [0x89, 0x50, 0x4E, 0x47].freeze
end

RSpec.describe "Metanorma::Plugin::Plantuml in a worker Ractor" do
  include RactorPluginSmoke

  let(:diagram) { shareable(PlantumlRactorProbe::DIAGRAM) }

  # Everything the plugin resolves at load time must be readable without a
  # Ractor boundary crossing: these are what a worker reads on every diagram.
  describe "load-time constants" do
    it "are shareable, so workers read them instead of raising" do
      constants = [
        Metanorma::Plugin::Plantuml::Wrapper::PLANTUML_JAR_PATH,
        Metanorma::Plugin::Plantuml::Wrapper::SUPPORTED_FORMATS,
        Metanorma::Plugin::Plantuml::Wrapper::DEFAULT_FORMAT,
        Metanorma::Plugin::Plantuml::Config::HOST_OS,
      ]

      expect(constants).to all(satisfy { |c| Ractor.shareable?(c) })
    end

    it "resolve the bundled JAR to a file that exists" do
      expect(File.exist?(Metanorma::Plugin::Plantuml::Wrapper.jar_path))
        .to be(true)
    end

    it "report the formats and the default to a worker" do
      expect_worker_value(PlantumlRactorProbe, :supported_formats, nil,
                          %w[png svg pdf txt eps])
      expect_worker_value(PlantumlRactorProbe, :default_format, nil, "png")
    end

    it "report the JAR path to a worker" do
      result = in_worker(PlantumlRactorProbe, :jar_path)
      expect(result.error_class).to be_nil
      expect(result.value).to eq(Metanorma::Plugin::Plantuml::Wrapper.jar_path)
    end
  end

  describe "Config#jvm_options" do
    it "builds the same options in a worker as in the main Ractor" do
      # RbConfig::CONFIG is a mutable Hash; a worker reading it raises
      # Ractor::IsolationError.
      expect_worker_value(PlantumlRactorProbe, :jvm_options, nil,
                          Metanorma::Plugin::Plantuml::Config.new.jvm_options)
    end
  end

  describe "Wrapper.available?" do
    it "answers in a worker instead of raising" do
      result = in_worker(PlantumlRactorProbe, :wrapper_available)
      expected = Metanorma::Plugin::Plantuml::Wrapper.available?

      expect(result.error_class).to be_nil
      expect(result.value).to eq(expected)
    end
  end

  describe "FilenameResolver" do
    it "extracts the diagram filename in a worker" do
      named = shareable("@startuml my_diagram\nalice -> bob\n@enduml")

      expect_worker_value(PlantumlRactorProbe, :extract_filename, named,
                          "my_diagram")
    end
  end

  describe "Wrapper.generate" do
    it "runs PlantUML in a worker Ractor and writes a real PNG" do
      result = in_worker(PlantumlRactorProbe, :generate_png, diagram)

      expect(result.error_class).to be_nil
      expect(result.value).to include(success: true)
      output_path = result.value[:output_path]
      expect(File.exist?(output_path)).to be(true)

      bytes = File.binread(output_path).bytes
      expect(bytes.first(4)).to eq(PlantumlRactorProbe::PNG_SIGNATURE)
    end

    it "reports a broken diagram as a generation error" do
      result = in_worker(
        PlantumlRactorProbe, :generate_broken_diagram,
        shareable(PlantumlRactorProbe::BROKEN_DIAGRAM)
      )

      expect(result.error_class).to be_nil
      expect(result.value[:success]).to be(false)
      expect(result.value[:error])
        .to be_a(Metanorma::Plugin::Plantuml::GenerationError)
    end

    it "gives parallel workers distinct output paths" do
      # The temp root is shared by every Ractor of the process; a
      # millisecond filename lets two workers write the same path. The
      # Ractors are all started before any result is read, so they really
      # do run at the same time.
      ractors = Array.new(3) do
        RactorPluginSmoke.run(PlantumlRactorProbe, :generate_png, diagram)
      end
      values = ractors.map { |r| RactorPluginSmoke.resolve(r) }

      expect(values.map { |v| v[0] }).to all(be(true))
      paths = values.map { |(_, value, _, _)| value[:output_path] }
      expect(paths).to eq(paths.uniq)
      expect(paths).to all(satisfy { |p| File.exist?(p) })
    end
  end

  describe "the per-Ractor Context" do
    it "is the one the worker reads its configuration from" do
      temp_dir = Dir.mktmpdir.dup.freeze

      result = in_worker(
        PlantumlRactorProbe, :generate_into_context_temp_dir, temp_dir
      )

      expect(result.error_class).to be_nil
      output_path = result.value[:output_path]
      expect(File.realpath(output_path)).to start_with(File.realpath(temp_dir))
      expect(File.exist?(output_path)).to be(true)
    end
  end

  describe "Backend.generate_file" do
    it "writes the image next to the document, from a worker" do
      dir = Dir.mktmpdir.dup.freeze
      result = in_worker(
        PlantumlRactorProbe, :backend_generate_file, shareable([dir, diagram])
      )

      expect(result.error_class).to be_nil
      relative = result.value
      expect(relative).to match(%r{\.\./_plantuml_images/plantuml_.*\.png})

      image = File.expand_path(File.join(dir, "images", relative))
      expect(File.exist?(image)).to be(true)
      expect(File.binread(image).bytes.first(4))
        .to eq(PlantumlRactorProbe::PNG_SIGNATURE)
    end
  end
end
