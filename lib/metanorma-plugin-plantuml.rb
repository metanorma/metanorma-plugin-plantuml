# frozen_string_literal: true

module Metanorma
  module Plugin
    module Plantuml
      CONFIGURATION_SNAPSHOT = :metanorma_plantuml_configuration

      class << self
        def configuration=(config)
          @configuration = config
          publish_ractor_state!
        end
      end

      # Main Ractor: the configured Config. A worker Ractor gets its own copy
      # built from the shareable snapshot published by #publish_ractor_state!
      def self.configuration
        return @configuration ||= Config.new if Ractor.current == Ractor.main

        Ractor.current[CONFIGURATION_SNAPSHOT] ||=
          config_from_snapshot(@configuration_snapshot)
      end

      def self.configure
        yield(configuration)
        publish_ractor_state!
      end

      # Freeze the current configuration values into a shareable snapshot for
      # worker Ractors. Call in the main Ractor before spawning workers.
      def self.publish_ractor_state!
        c = (@configuration ||= Config.new)
        @configuration_snapshot = Ractor.make_shareable(
          { java_path: c.java_path&.dup, memory_limit: c.memory_limit&.dup,
            temp_dir: c.temp_dir&.dup }.freeze,
        )
      end

      def self.config_from_snapshot(snap)
        c = Config.new
        snap or return c
        c.java_path = snap[:java_path] if snap[:java_path]
        c.memory_limit = snap[:memory_limit] if snap[:memory_limit]
        c.temp_dir = snap[:temp_dir] if snap[:temp_dir]
        c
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
