# frozen_string_literal: true

module Metanorma
  module Plugin
    module Plantuml
      # What PlantUML runs with in one Ractor: its Config. The caller
      # creates one per Ractor and hands it the Config it wants there (a
      # Ractor boundary copies it, so the worker owns its own); a Ractor
      # without a bound Context gets the default Config.
      #
      #   # in the main Ractor
      #   PlantUML.configure { |c| c.java_path = "/usr/bin/java" }
      #   config = PlantUML.configuration
      #
      #   # per worker
      #   Ractor.new(config) do |c|
      #     PlantUML::Context.current = PlantUML::Context.new(c)
      #     ...
      #   end
      class Context
        CONTEXT_KEY = :__metanorma_plantuml_context__

        attr_writer :configuration

        def initialize(configuration = Config.new)
          @configuration = configuration
        end

        # The Config of this Context; the default one when none is set.
        def configuration
          @configuration ||= Config.new
        end

        class << self
          # The Context of the calling Ractor: the one bound with
          # #current=, or a default one built on first use.
          def current
            Ractor.current[CONTEXT_KEY] ||= new
          end

          # Binds +context+ to the calling Ractor.
          def current=(context)
            Ractor.current[CONTEXT_KEY] = context
          end
        end
      end

      def self.configuration
        Context.current.configuration
      end

      def self.configuration=(config)
        Context.current.configuration = config
      end

      def self.configure
        yield(configuration)
        configuration
      end

      # Loads every file this gem autoloads, in the calling Ractor.
      #
      # Run it in the main Ractor before starting workers. Otherwise the
      # first worker to touch a constant runs the require itself, and that
      # require is not Ractor-safe: Wrapper reads Gem::Specification, which
      # is unreachable off the main Ractor. Asciidoctor evaluates extension
      # groups when a document is activated, so the processor constants are
      # resolved per document — that is, in the worker.
      def self.resolve_autoloads!
        constants.each do |name|
          const_get(name) if autoload?(name)
        end
        nil
      end

      # Registers the plugin's Asciidoctor extensions.
      #
      # Call this instead of writing the `Asciidoctor::Extensions.register`
      # block yourself. A block written at the top level has the main object
      # as its self, which is not shareable, so the group it creates cannot
      # be shared between Ractors — Metanorma::Compile::RactorSeal.seal!
      # refuses it and worker Ractors never see the extension. The block
      # below is defined in this module's body, so its self is the Module,
      # which is shareable.
      #
      # Registration belongs to the main Ractor (Asciidoctor keeps the
      # groups in a module ivar), and it loads the processors first so that
      # no worker ever has to.
      def self.register_extensions
        resolve_autoloads!

        Asciidoctor::Extensions.register do
          block_macro Metanorma::Plugin::Plantuml::ImageBlockMacroProcessor
          block Metanorma::Plugin::Plantuml::BlockProcessor
        end
      end

      autoload :PlantumlError,
               "metanorma/plugin/plantuml/plantuml_error"
      autoload :JarNotFoundError,
               "metanorma/plugin/plantuml/jar_not_found_error"
      autoload :JavaNotFoundError,
               "metanorma/plugin/plantuml/java_not_found_error"
      autoload :GenerationError,
               "metanorma/plugin/plantuml/generation_error"
      autoload :InvalidFormatError,
               "metanorma/plugin/plantuml/invalid_format_error"
      autoload :Config, "metanorma/plugin/plantuml/config"
      autoload :Utils, "metanorma/plugin/plantuml/utils"
      autoload :FilenameResolver,
               "metanorma/plugin/plantuml/filename_resolver"
      autoload :Wrapper, "metanorma/plugin/plantuml/wrapper"
      autoload :Backend, "metanorma/plugin/plantuml/backend"
      autoload :BlockProcessorBase,
               "metanorma/plugin/plantuml/block_processor_base"
      autoload :BlockProcessor,
               "metanorma/plugin/plantuml/block_processor"
      autoload :ImageBlockMacroProcessor,
               "metanorma/plugin/plantuml/image_block_macro_processor"
    end
  end
end

require "metanorma/plugin/plantuml/version"

require_relative "metanorma/plugin/plantuml/model_hook"
