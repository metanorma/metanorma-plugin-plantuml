# frozen_string_literal: true

require "spec_helper"
require "tmpdir"
require "metanorma"
require "metanorma/document/builder"
require "metanorma/document/builder/source"

# PlantUML `plantuml_image::` block macros through the model front end: the
# plugin's before_parse hook expands each macro into an AsciiDoc image
# block rendered by the bundled PlantUML backend, which the source builder
# parses into CoreModel Image nodes.
RSpec.describe "PlantUML block macros through the model front end" do
  let(:dir) { Dir.mktmpdir("plantuml-macro") }
  let(:docfile) { File.join(dir, "doc.adoc") }
  let(:fixtures) { File.expand_path("../../../fixtures/plantuml", __dir__) }

  after { FileUtils.remove_entry(dir) }

  before do
    skip "PlantUML not available" unless
      Metanorma::Plugin::Plantuml::Wrapper.available?
  end

  def parse(source)
    Metanorma::Document::Builder::Source.parse(
      source, format: :asciidoc, base_dir: dir, docfile: docfile,
      resolve_includes: true,
    )
  end

  def copy_fixture(name)
    FileUtils.copy_file(File.join(fixtures, name), File.join(dir, name))
  end

  def images(document)
    collector = Ceradoc::Visitor::Collector.new(Ceradoc::CoreModel::Image)
    document.accept(collector)
    collector.items
  end

  def source_blocks(document)
    collector = Ceradoc::Visitor::Collector.new(
      Ceradoc::CoreModel::SourceBlock,
    )
    document.accept(collector)
    collector.items
  end

  it "renders a diagram from the macro's file" do
    copy_fixture("plantuml-lrg-25-10-1.puml")
    copy_fixture("sequences.puml")
    source = <<~ADOC
      = Doc
      :imagesdir: images

      plantuml_image::plantuml-lrg-25-10-1.puml[]
    ADOC

    document = parse(source)
    rendered = images(document).first

    expect(rendered.src).to match(%r{\A\.\./_plantuml_images/.+\.png\z})
    expect(Dir.glob(File.join(dir, "_plantuml_images", "*.png")).size).to eq(1)
  end

  it "honours the layout option" do
    copy_fixture("plantuml-lrg-layout-option.puml")
    source = <<~ADOC
      = Doc
      :imagesdir: images

      plantuml_image::plantuml-lrg-layout-option.puml[layout=dot]
    ADOC

    document = parse(source)

    expect(images(document).size).to eq(1)
    expect(Dir.glob(File.join(dir, "_plantuml_images", "*.png")).size).to eq(1)
  end

  it "resolves includedirs from the macro attributes" do
    copy_fixture("plantuml-lrg-25-10-1-include.puml")
    include_path = File.join(fixtures, "test_include_path")
    source = <<~ADOC
      = Doc
      :imagesdir: images

      plantuml_image::plantuml-lrg-25-10-1-include.puml[includedirs=#{include_path}]
    ADOC

    document = parse(source)

    expect(images(document).size).to eq(1)
    expect(Dir.glob(File.join(dir, "_plantuml_images", "*.png")).size).to eq(1)
  end

  it "renders the format and attributes given on the macro" do
    copy_fixture("plantuml-lrg-1-12-simple.puml")
    source = <<~ADOC
      = Doc
      :imagesdir: images

      plantuml_image::plantuml-lrg-1-12-simple.puml[format=svg,width=200,alt="Macro diagram"]
    ADOC

    document = parse(source)
    rendered = images(document).first

    expect(rendered.src).to match(%r{\A\.\./_plantuml_images/.+\.svg\z})
    expect(rendered.width).to eq("200")
    expect(rendered.alt).to eq("Macro diagram")
    expect(Dir.glob(File.join(dir, "_plantuml_images", "*.svg")).size).to eq(1)
  end

  it "renders the document's plantuml-image-format by default" do
    copy_fixture("plantuml-lrg-1-12-simple.puml")
    source = <<~ADOC
      = Doc
      :imagesdir: images
      :plantuml-image-format: svg

      plantuml_image::plantuml-lrg-1-12-simple.puml[]
    ADOC

    document = parse(source)
    rendered = images(document).first

    expect(rendered.src).to match(%r{\A\.\./_plantuml_images/.+\.svg\z})
    expect(Dir.glob(File.join(dir, "_plantuml_images", "*.svg")).size).to eq(1)
  end

  it "renders multiple macros in one document" do
    copy_fixture("plantuml-lrg-25-10-1-include.puml")
    copy_fixture("plantuml-lrg-25-10-2.puml")
    copy_fixture("sequences.puml")
    include_path = File.join(fixtures, "test_include_path")
    source = <<~ADOC
      = Doc
      :imagesdir: images
      :plantuml-includedirs: #{fixtures}

      plantuml_image::plantuml-lrg-25-10-1-include.puml[includedirs=#{include_path}]

      plantuml_image::plantuml-lrg-25-10-2.puml[]
    ADOC

    document = parse(source)

    expect(images(document).size).to eq(2)
    expect(Dir.glob(File.join(dir, "_plantuml_images", "*.png")).size).to eq(2)
  end

  describe "error handling" do
    it "falls back to a plantuml listing on an invalid diagram" do
      copy_fixture("plantuml-lrg-1-12-invalid.puml")
      source = <<~ADOC
        = Doc

        plantuml_image::plantuml-lrg-1-12-invalid.puml[]
      ADOC

      document = nil
      expect { document = parse(source) }
        .to output(/@startuml without matching @enduml in PlantUML!/)
        .to_stderr

      block = source_blocks(document).first
      expect(block.language).to eq("plantuml")
      expect(block.content).to eq("plantuml-lrg-1-12-invalid.puml")
    end

    it "shows the target as the listing body when PlantUML is disabled" do
      copy_fixture("plantuml-lrg-1-12-simple.puml")
      source = <<~ADOC
        = Doc
        :plantuml-disabled:

        plantuml_image::plantuml-lrg-1-12-simple.puml[]
      ADOC

      document = nil
      expect { document = parse(source) }
        .to output(/PlantUML processing disabled/).to_stderr

      block = source_blocks(document).first
      expect(block.language).to eq("plantuml")
      expect(block.content).to eq("plantuml-lrg-1-12-simple.puml")
    end
  end
end
