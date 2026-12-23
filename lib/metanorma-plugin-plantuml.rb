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
