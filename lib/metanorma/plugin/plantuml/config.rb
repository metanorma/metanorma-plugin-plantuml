# frozen_string_literal: true

require "rbconfig"

module Metanorma
  module Plugin
    module Plantuml
      class Config
        # The host OS, read once here in the Ractor that requires the gem.
        # RbConfig::CONFIG is a mutable Hash: reading it from a non-main
        # Ractor raises Ractor::IsolationError, and #jvm_options runs on
        # every generation. A frozen String is shareable, so workers can
        # read this constant instead.
        HOST_OS = RbConfig::CONFIG["host_os"].to_s.dup.freeze

        # Added on macOS so the JVM does not put a dock icon up.
        APPLE_AWT_OPTION = "-Dapple.awt.UIElement=true"

        attr_accessor :java_path, :memory_limit, :temp_dir

        def initialize
          @java_path = "java"
          @memory_limit = "1024m"
          @temp_dir = nil
        end

        def jvm_options
          options = [
            "-Xss5m",
            "-Xmx#{memory_limit}",
            "-Djava.awt.headless=true",
          ]

          options << APPLE_AWT_OPTION if HOST_OS.match?(/darwin|mac os/)

          options
        end
      end
    end
  end
end
