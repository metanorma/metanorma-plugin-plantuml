# frozen_string_literal: true

require "bundler/setup"
require "metanorma-plugin-plantuml"
require "rspec"
require "tempfile"
require "fileutils"

# The Ractor smoke-test harness shared with the other metanorma-plugin-*
# gems; see its own documentation for the pattern.
require_relative "support/ractor_plugin_smoke"

RSpec.configure do |config|
  config.example_status_persistence_file_path = ".rspec_status"
  config.disable_monkey_patching!

  config.expect_with :rspec do |c|
    c.syntax = :expect
  end
end

def fixtures_path(path)
  File.join(File.expand_path("./fixtures/plantuml", __dir__), path)
end

class TestDocument
  attr_reader :attributes

  def initialize(temp_dir, attrs = {})
    @attributes = {
      "docdir" => temp_dir,
      "imagesdir" => "images",
      "plantuml-image-format" => "png",
    }.merge(attrs)
  end

  def attr(key)
    @attributes[key]
  end
end

class TestParent
  attr_reader :document

  def initialize(document)
    @document = document
  end
end
