# frozen_string_literal: true

require "spec_helper"
require "open3"
require "rbconfig"
require "tmpdir"
require "metanorma"
require "metanorma/document/builder"
require "metanorma/document/builder/source"
require "metanorma/plugin/plantuml/model/directive_parser"
require "metanorma/plugin/plantuml/model/document"
require "metanorma/plugin/plantuml/model/source"

# Exercises the Ceradoc model front end: no Asciidoctor extension, block
# processor or document is involved; the plugin's before_parse hook expands
# `[plantuml]` blocks and `plantuml_image::` macros into AsciiDoc image blocks
# rendered by the bundled PlantUML backend.
RSpec.describe "metanorma-plugin-plantuml model front end" do
  let(:dir) { Dir.mktmpdir("plantuml-model") }
  let(:docfile) { File.join(dir, "doc.adoc") }

  after { FileUtils.remove_entry(dir) }

  def parse(source, base_dir: dir, docfile: docfile)
    Metanorma::Document::Builder::Source.parse(
      source,
      format: :asciidoc,
      base_dir: base_dir,
      docfile: docfile,
      resolve_includes: true,
    )
  end

  def nodes_of(document, klass)
    collector = Ceradoc::Visitor::Collector.new(klass)
    document.accept(collector)
    collector.items
  end

  def images(document)
    nodes_of(document, Ceradoc::CoreModel::Image)
  end

  def source_blocks(document)
    nodes_of(document, Ceradoc::CoreModel::SourceBlock)
  end

  def copy_fixture(name, target_dir = dir)
    FileUtils.copy_file(
      File.join(__dir__, "..", "..", "..", "fixtures", "model", name),
      File.join(target_dir, name),
    )
  end

  describe Metanorma::Plugin::Plantuml::Model::DirectiveParser do
    it "parses a style and named attributes, unquoting values" do
      style, attrs = described_class.attrlist_line(
        "[plantuml,format=svg,id=fig1,alt=\"A figure, with comma\"]\n",
      )

      expect(style).to eq("plantuml")
      expect(attrs).to eq(
        "format" => "svg", "id" => "fig1",
        "alt" => "A figure, with comma"
      )
    end

    it "parses the id/role shorthand" do
      style, attrs = described_class.attrlist_line("[plantuml#fig1.wide]\n")

      expect(style).to eq("plantuml")
      expect(attrs).to eq("id" => "fig1", "role" => "wide")
    end

    it "parses a plantuml_image block macro line" do
      macro = described_class.block_macro(
        "plantuml_image::sub/d.puml[id=fig1,width=300,alt=Pic]\n",
        %w[plantuml_image],
      )

      expect(macro).to eq(
        ["plantuml_image", "sub/d.puml",
         { "id" => "fig1", "width" => "300", "alt" => "Pic" }]
      )
    end

    it "ignores other block macros" do
      expect(described_class.block_macro("other::x[]\n", %w[plantuml_image]))
        .to be_nil
    end
  end

  describe Metanorma::Plugin::Plantuml::Model::Document do
    it "carries the document paths and source attributes" do
      document = described_class.new(base_dir: dir, docfile: docfile)
      document.set_attribute("plantuml-image-format", "svg")

      expect(document.attributes["docfile"]).to eq(docfile)
      expect(document.attributes["docdir"]).to eq(dir)
      expect(document.attr("plantuml-image-format")).to eq("svg")
      expect(document.attr("plantuml_image_format")).to eq("svg")
      expect(document.attr("missing")).to be_nil
    end

    it "resolves macro targets against the document directory" do
      document = described_class.new(base_dir: dir, docfile: docfile)

      expect(document.path_resolver.system_path("sub/d.puml", dir))
        .to eq(File.join(dir, "sub", "d.puml"))
    end
  end

  describe "option resolution" do
    let(:document) do
      Metanorma::Plugin::Plantuml::Model::Document.new(
        base_dir: dir, docfile: docfile
      )
    end

    let(:probe) do
      Class.new do
        include Metanorma::Plugin::Plantuml::DirectiveOptions
        public :parse_formats, :parse_block_options,
               :parse_image_macro_options
      end.new
    end

    it "selects the requested formats and drops unsupported ones" do
      expect(probe.parse_formats({ "formats" => "svg, png, bmp" }, document))
        .to eq(%w[svg png])
      expect(probe.parse_formats({ "format" => "SVG" }, document))
        .to eq(["svg"])
      expect(probe.parse_formats({ "format" => "bmp" }, document))
        .to eq(["png"])
    end

    it "uses the document format attribute as default" do
      document.set_attribute("plantuml-image-format", "svg")

      expect(probe.parse_formats({}, document)).to eq(["svg"])
    end

    it "resolves includedirs relative to the document directory" do
      document.set_attribute("plantuml-includedirs", "doc_inc")
      options = probe.parse_block_options(
        document, "includedirs" => "block_inc;#{File.join(dir, 'abs')}",
      )

      expect(options[:includedirs]).to eq(
        [
          File.join(dir, "doc_inc"),
          File.join(dir, "block_inc"),
          File.join(dir, "abs"),
        ],
      )
    end

    it "adds the diagram file's directory to macro includedirs" do
      FileUtils.mkdir_p(File.join(dir, "sub"))
      options = probe.parse_image_macro_options(
        document, "sub/d.puml", "layout" => "Dot"
      )

      expect(options[:includedirs]).to include(File.join(dir, "sub"))
      expect(options[:layout]).to eq("dot")
    end
  end

  describe "source preprocessing" do
    it "leaves directives inside other delimited blocks untouched" do
      source = <<~ADOC
        = Doc

        ----
        [plantuml]
        ....
        @startuml
        A -> B
        @enduml
        ....
        ----
      ADOC

      document = parse(source)

      expect(images(document)).to be_empty
      literal = nodes_of(document, Ceradoc::CoreModel::SourceBlock).first
      expect(literal.content).to include("[plantuml]")
    end

    it "falls back to a plantuml listing when processing is disabled" do
      source = <<~ADOC
        = Doc
        :plantuml-disabled:

        == Clause

        [plantuml,id=fig1]
        ....
        @startuml
        Alice -> Bob: Authentication Request
        @enduml
        ....
      ADOC

      document = nil
      expect { document = parse(source) }
        .to output(/PlantUML processing disabled/).to_stderr

      expect(images(document)).to be_empty
      block = source_blocks(document).first
      expect(block.language).to eq("plantuml")
      expect(block.content).to include("Alice -> Bob: Authentication Request")
    end

    it "shows the target as the listing body for a disabled macro" do
      source = <<~ADOC
        = Doc
        :plantuml-disabled:

        plantuml_image::missing.puml[]
      ADOC

      document = nil
      expect { document = parse(source) }
        .to output(/PlantUML processing disabled/).to_stderr

      block = source_blocks(document).first
      expect(block.language).to eq("plantuml")
      expect(block.content).to eq("missing.puml")
    end

    it "falls back on a mismatched @start/@end without invoking Java" do
      source = <<~ADOC
        = Doc

        [plantuml]
        ....
        @startuml
        Alice -> Bob: Authentication Request
        ....
      ADOC

      document = nil
      expect { document = parse(source) }
        .to output(/@startuml without matching @enduml/).to_stderr

      block = source_blocks(document).first
      expect(block.language).to eq("plantuml")
      expect(block.content).to include("@startuml")
      expect(Dir.glob(File.join(dir, "_plantuml_images", "*"))).to be_empty
    end

    it "falls back to a listing when the macro's file is missing" do
      skip "PlantUML not available" unless
        Metanorma::Plugin::Plantuml::Wrapper.available?

      source = <<~ADOC
        = Doc

        plantuml_image::missing.puml[]
      ADOC

      document = nil
      expect { document = parse(source) }
        .to output(/missing\.puml/).to_stderr

      block = source_blocks(document).first
      expect(block.language).to eq("plantuml")
      expect(block.content).to eq("missing.puml")
    end

    it "honours an attribute entry unset directive" do
      source = <<~ADOC
        = Doc
        :plantuml-disabled:
        :!plantuml-disabled:

        [plantuml]
        ....
        @startuml
        Alice -> Bob: Authentication Request
        @enduml
        ....
      ADOC

      # Without Java the block still falls back, but as "not installed"
      # rather than "processing disabled"; the attribute unset is what is
      # under test here.
      unless Metanorma::Plugin::Plantuml::Wrapper.available?
        skip "PlantUML not available"
      end

      document = parse(source)
      expect(images(document).size).to eq(1)
    end
  end

  describe "rendering through the bundled PlantUML backend" do
    before do
      skip "PlantUML not available" unless
        Metanorma::Plugin::Plantuml::Wrapper.available?
    end

    it "renders blocks and macros with attributes and includedirs" do
      FileUtils.mkdir_p(File.join(dir, "inc"))
      File.write(File.join(dir, "inc", "part.puml"),
                 "Alice -> Bob: included")
      copy_fixture("diagram.puml")
      source = <<~ADOC
        = Doc
        :imagesdir: images

        == Clause

        [plantuml,title="Sequence diagram",width=300,alt="Inline diagram",includedirs="inc"]
        ....
        @startuml
        !include part.puml
        @enduml
        ....

        plantuml_image::diagram.puml[format=svg,width=200,alt="Macro diagram"]
      ADOC

      document = parse(source)
      rendered = images(document)

      expect(rendered.size).to eq(2)
      png, svg = rendered
      expect(png.src).to match(%r{\A\.\./_plantuml_images/.+\.png\z})
      expect(png.alt).to eq("Inline diagram")
      expect(png.width).to eq("300")
      expect(png.title).to eq("Sequence diagram")
      expect(svg.src).to match(%r{\A\.\./_plantuml_images/.+\.svg\z})
      expect(svg.alt).to eq("Macro diagram")
      expect(svg.width).to eq("200")

      expect(Dir.glob(File.join(dir, "_plantuml_images", "*.png")).size)
        .to eq(1)
      expect(Dir.glob(File.join(dir, "_plantuml_images", "*.svg")).size)
        .to eq(1)
    end

    it "renders a block in an included file using the document's attributes" do
      FileUtils.mkdir_p(File.join(dir, "sections"))
      File.write(File.join(dir, "sections", "s1.adoc"), <<~ADOC)

        == Clause

        [plantuml]
        ....
        @startuml
        Alice -> Bob: from include
        @enduml
        ....
      ADOC
      source = <<~ADOC
        = Doc
        :imagesdir: images

        include::sections/s1.adoc[]
      ADOC

      document = parse(source)

      expect(images(document).size).to eq(1)
      expect(images(document).first.src)
        .to match(%r{\A\.\./_plantuml_images/.+\.png\z})
      expect(Dir.glob(File.join(dir, "_plantuml_images", "*.png")).size)
        .to eq(1)
    end

    it "renders every requested format and emits the first as target" do
      source = <<~ADOC
        = Doc

        [plantuml,formats="svg,png",alt="Both"]
        ....
        @startuml
        Alice -> Bob: both
        @enduml
        ....
      ADOC

      document = parse(source)
      rendered = images(document).first

      expect(rendered.src).to match(%r{_plantuml_images/.+\.svg\z})
      expect(rendered.alt).to eq("Both")
      expect(Dir.glob(File.join(dir, "_plantuml_images", "*.svg")).size)
        .to eq(1)
      expect(Dir.glob(File.join(dir, "_plantuml_images", "*.png")).size)
        .to eq(1)
    end
  end

  describe "loading the model hook" do
    it "does not load Asciidoctor" do
      out, err, status = Open3.capture3(
        RbConfig.ruby, "-e",
        'require "metanorma-plugin-plantuml"; ' \
        'print defined?(::Asciidoctor).inspect'
      )

      expect(status).to be_success, err
      expect(out).to eq("nil")
    end
  end

  describe "Metanorma::Compile with frontend: :model" do
    before do
      skip "PlantUML not available" unless
        Metanorma::Plugin::Plantuml::Wrapper.available?
    end

    it "compiles a fixture document to semantic XML with rendered figures" do
      copy_fixture("diagram.puml")
      source = File.join(dir, "document.adoc")
      copy_fixture("plantuml_document.adoc", dir)
      FileUtils.mv(File.join(dir, "plantuml_document.adoc"), source)

      compile = Metanorma::Compile.new
      compile.compile(
        source,
        type: :standoc,
        frontend: :model,
        extension_keys: [:xml],
        agree_to_terms: true,
        install_fonts: false,
      )

      expect(compile.errors).to be_empty
      xml = File.read(File.join(dir, "document.xml"))
      expect(xml.scan("<image ").size).to eq(2)
      expect(xml).to include("_plantuml_images/")
      expect(xml).to include('mimetype="image/png"')
      expect(Dir.glob(File.join(dir, "_plantuml_images", "*.png")).size)
        .to eq(2)
    end
  end
end
