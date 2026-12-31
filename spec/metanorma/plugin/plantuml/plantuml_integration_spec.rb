# frozen_string_literal: true

require "spec_helper"
require "tmpdir"
require "metanorma"
require "metanorma/document/builder"
require "metanorma/document/builder/source"

# PlantUML `[plantuml]` blocks through the model front end: the plugin's
# before_parse hook expands each block into an AsciiDoc image block
# rendered by the bundled PlantUML backend, which the source builder
# parses into CoreModel Image nodes.
RSpec.describe "PlantUML blocks through the model front end" do
  let(:dir) { Dir.mktmpdir("plantuml-block") }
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

  it "renders a diagram as a PNG image block" do
    source = <<~ADOC
      = Doc
      :imagesdir: images

      [plantuml]
      ....
      @startuml
      Alice -> Bob: Authentication Request
      Bob --> Alice: Authentication Response
      @enduml
      ....
    ADOC

    document = parse(source)
    rendered = images(document).first

    expect(rendered.src).to match(%r{\A\.\./_plantuml_images/.+\.png\z})
    expect(Dir.glob(File.join(dir, "_plantuml_images", "*.png")).size).to eq(1)
  end

  it "renders a diagram that includes a file from includedirs" do
    includedirs = File.join(fixtures, "test_include_path")
    source = <<~ADOC
      = Doc
      :imagesdir: images

      [plantuml,includedirs="#{includedirs}"]
      ....
      @startuml
      !include sequences-a.puml!1
      @enduml
      ....
    ADOC

    document = parse(source)
    rendered = images(document).first

    expect(rendered.src).to match(%r{\A\.\./_plantuml_images/.+\.png\z})
    expect(Dir.glob(File.join(dir, "_plantuml_images", "*.png")).size).to eq(1)
  end

  it "renders SVG when the document sets plantuml-image-format" do
    source = <<~ADOC
      = Doc
      :imagesdir: images
      :plantuml-image-format: svg

      [plantuml]
      ....
      @startuml
      Alice -> Bob: Authentication Request
      Bob --> Alice: Authentication Response
      @enduml
      ....
    ADOC

    document = parse(source)
    rendered = images(document).first

    expect(rendered.src).to match(%r{\A\.\./_plantuml_images/.+\.svg\z})
    expect(Dir.glob(File.join(dir, "_plantuml_images", "*.svg")).size).to eq(1)
  end

  it "renders every block of a document with multiple diagrams" do
    source = <<~ADOC
      = Doc
      :imagesdir: images

      [plantuml]
      ....
      @startuml
      Alice -> Bob: First Request
      @enduml
      ....

      [plantuml]
      ....
      @startuml
      Charlie -> Dave: Second Request
      @enduml
      ....
    ADOC

    document = parse(source)

    expect(images(document).size).to eq(2)
    expect(Dir.glob(File.join(dir, "_plantuml_images", "*.png")).size).to eq(2)
  end

  it "renders multiple diagrams that include files" do
    source = <<~ADOC
      = Doc
      :imagesdir: images
      :plantuml-includedirs: #{fixtures}

      [plantuml]
      ....
      @startuml
      !include sequences.puml!1
      @enduml
      ....

      [plantuml]
      ....
      @startuml
      !include components.puml!FRONTEND
      !include components.puml!BACKEND

      WebApp --> APIGateway
      MobileApp --> APIGateway
      APIGateway --> DB
      @enduml
      ....
    ADOC

    document = parse(source)

    expect(images(document).size).to eq(2)
    expect(Dir.glob(File.join(dir, "_plantuml_images", "*.png")).size).to eq(2)
  end

  it "names the image after a named diagram (issue #673)" do
    source = <<~ADOC
      = Doc
      :imagesdir: images

      [plantuml]
      ....
      @startuml uml_Global

      class Global {
        Version: string
      }

      Global *-- Product1
      Global *-- Product2
      Global *-- Product3
      @enduml
      ....
    ADOC

    document = parse(source)
    rendered = images(document).first

    expect(rendered.src).to match(%r{\A\.\./_plantuml_images/uml_Global\.png\z})
    expect(File.exist?(File.join(dir, "_plantuml_images",
                                 "uml_Global.png"))).to be(true)
  end

  describe "error handling" do
    it "falls back to a plantuml listing on mismatched delimiters" do
      source = <<~ADOC
        = Doc

        [plantuml]
        ....
        @startuml
        Alice -> Bob: Authentication Request
        Bob --> Alice: Authentication Response
        ....
      ADOC

      document = nil
      expect { document = parse(source) }
        .to output(/@startuml without matching @enduml in PlantUML!/)
        .to_stderr

      block = source_blocks(document).first
      expect(block.language).to eq("plantuml")
      expect(block.content).to include("@startuml")
      expect(block.content).to include("Alice -> Bob: Authentication Request")
    end

    it "falls back to a plantuml listing when PlantUML is disabled" do
      source = <<~ADOC
        = Doc
        :plantuml-disabled:

        [plantuml]
        ....
        @startuml
        Alice -> Bob: Authentication Request
        Bob --> Alice: Authentication Response
        @enduml
        ....
      ADOC

      document = nil
      expect { document = parse(source) }
        .to output(/PlantUML processing disabled/).to_stderr

      block = source_blocks(document).first
      expect(block.language).to eq("plantuml")
      expect(block.content).to include("@startuml")
    end
  end
end
