# frozen_string_literal: true

require "pathname"

module Metanorma
  module Plugin
    module Plantuml
      # Option resolution shared by the Asciidoctor block/macro processors and
      # the Ceradoc model front end. No Asciidoctor types are referenced here,
      # so the model front end can include it without loading Asciidoctor.
      module DirectiveOptions
        private

        def parse_doc_includedirs(document)
          docdir = document.attributes["docdir"]
          includedirs = document.attr("plantuml-includedirs")&.split(";") || []

          includedirs.map! do |includedir|
            if Pathname.new(includedir).relative?
              Pathname.new(docdir).join(includedir).to_s
            else
              includedir
            end
          end

          includedirs.compact.uniq
        end

        def parse_formats(attrs, document) # rubocop:disable Metrics/CyclomaticComplexity, Metrics/PerceivedComplexity, Metrics/AbcSize, Metrics/MethodLength
          if attrs["formats"]
            formats = attrs["formats"].split(",").map(&:strip).map(&:downcase)
            return formats.select { |f| valid_format?(f) }
          end

          if attrs["format"]
            format = attrs["format"].strip.downcase
            return [format] if valid_format?(format)
          end

          default_format = document
            .attr("plantuml-image-format")&.strip&.downcase ||
            Wrapper::DEFAULT_FORMAT

          [default_format]
        end

        def valid_format?(format)
          Wrapper::SUPPORTED_FORMATS.include?(format)
        end

        def add_attrs_to_includedirs(document, attrs, includedirs)
          docdir = document.attributes["docdir"]
          attrs_includedirs = attrs["includedirs"]&.split(";") || []

          attrs_includedirs.each do |attrs_includedir|
            includedirs << if Pathname.new(attrs_includedir).relative?
                             Pathname.new(docdir).join(attrs_includedir).to_s
                           else
                             attrs_includedir
                           end
          end

          includedirs.compact.uniq
        end

        def add_image_path_to_includedirs(document, image_path, includedirs)
          docdir = document.attributes["docdir"]
          includedirs << File.dirname(
            document.path_resolver.system_path(image_path, docdir),
          )
          includedirs.compact.uniq
        end

        def layout_option(attrs)
          attrs["layout"]&.strip&.downcase
        end

        # Options for a `[plantuml]` literal block.
        def parse_block_options(document, attrs)
          options = {
            includedirs: add_attrs_to_includedirs(
              document, attrs, parse_doc_includedirs(document)
            ),
          }
          layout = layout_option(attrs)
          options[:layout] = layout if layout
          options
        end

        # Options for a `plantuml_image::file.puml[]` block macro.
        def parse_image_macro_options(document, target, attrs)
          options = {}
          options[:includedirs] = parse_doc_includedirs(document)
          options[:includedirs] = add_attrs_to_includedirs(
            document, attrs, options[:includedirs]
          )
          options[:includedirs] = add_image_path_to_includedirs(
            document, target, options[:includedirs]
          )
          layout = layout_option(attrs)
          options[:layout] = layout if layout
          options
        end
      end
    end
  end
end
