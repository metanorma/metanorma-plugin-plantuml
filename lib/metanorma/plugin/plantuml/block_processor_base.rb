# frozen_string_literal: true

require "asciidoctor"
require "asciidoctor/extensions"
require_relative "directive_options"

module Metanorma
  module Plugin
    module Plantuml
      module BlockProcessorBase
        include DirectiveOptions

        def abort(parent, text, attrs, msg)
          warn msg
          attrs["language"] = "plantuml"
          create_listing_block(
            parent,
            text,
            attrs.reject { |k, _v| k.to_s.match?(/^\d+$/) },
          )
        end

        private

        def process_image_block(parent, source, attrs, formats, options) # rubocop:disable Metrics/MethodLength
          if formats.length == 1
            filename = Backend.generate_file(
              parent, source, format_override: formats.first, options: options
            )
            through_attrs = Backend.generate_attrs(attrs)
            through_attrs["target"] = filename
          else
            through_attrs = Backend
              .generate_multiple_files(
                parent, source, formats, attrs, options: options
              )
          end

          create_image_block parent, through_attrs
        end
      end
    end
  end
end
