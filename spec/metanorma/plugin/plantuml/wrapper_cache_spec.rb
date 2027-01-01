# frozen_string_literal: true

require "spec_helper"
require "tmpdir"

RSpec.describe "Metanorma::Plugin::Plantuml::Wrapper render cache" do
  let(:diagram) { "@startuml\nAlice -> Bob: Hello\n@enduml" }
  let(:wrapper) { Metanorma::Plugin::Plantuml::Wrapper }

  around do |example|
    Dir.mktmpdir("plantuml-cache-spec") do |dir|
      @cache_dir = File.join(dir, "cache")
      @out_dir = File.join(dir, "out")
      previous = ENV.fetch("METANORMA_PLANTUML_CACHE", nil)
      ENV["METANORMA_PLANTUML_CACHE"] = @cache_dir
      example.run
    ensure
      if previous.nil?
        ENV.delete("METANORMA_PLANTUML_CACHE")
      else
        ENV["METANORMA_PLANTUML_CACHE"] = previous
      end
    end
  end

  # A render would start a JVM; the spec stubs the execution itself and
  # writes the image bytes the cache stores and serves.
  def stub_render(calls)
    allow(wrapper).to receive(:ensure_jar_available!)
    allow(wrapper).to receive(:java_available?).and_return(true)
    allow(wrapper).to receive(:execute_plantuml) do |content, format, output_file, _options|
      calls << [content, format]
      File.binwrite(output_file, "rendered #{format} #{content.hash}")
    end
  end

  it "serves a repeated render of the same diagram from the cache" do
    calls = []
    stub_render(calls)
    first = File.join(@out_dir, "one.png")
    second = File.join(@out_dir, "two.png")

    one = wrapper.generate(diagram, format: "png", output_file: first)
    two = wrapper.generate(diagram, format: "png", output_file: second)

    expect(one[:success]).to be(true)
    expect(two[:success]).to be(true)
    expect(calls.size).to eq(1)
    expect(File.binread(second)).to eq(File.binread(first))
  end

  it "keys the cache by content and format" do
    calls = []
    stub_render(calls)
    wrapper.generate(diagram, format: "png",
                               output_file: File.join(@out_dir, "a.png"))
    wrapper.generate("#{diagram}\n' changed", format: "png",
                                              output_file: File.join(@out_dir, "b.png"))
    wrapper.generate(diagram, format: "svg",
                               output_file: File.join(@out_dir, "c.svg"))

    expect(calls.size).to eq(3)
  end

  it "disables the cache with METANORMA_PLANTUML_CACHE=0" do
    calls = []
    stub_render(calls)
    ENV["METANORMA_PLANTUML_CACHE"] = "0"

    wrapper.generate(diagram, format: "png",
                               output_file: File.join(@out_dir, "a.png"))
    wrapper.generate(diagram, format: "png",
                               output_file: File.join(@out_dir, "b.png"))

    expect(calls.size).to eq(2)
  end

  it "memoizes the java availability probe per command" do
    Ractor.current[wrapper::JAVA_AVAILABILITY_KEY] = {}
    previous = Metanorma::Plugin::Plantuml.configuration
    Dir.mktmpdir("plantuml-java-spec") do |dir|
      probe_log = File.join(dir, "probes.log")
      java = File.join(dir, "java")
      File.write(java, <<~SH)
        #!/bin/sh
        echo probe >> "#{probe_log}"
        exit 0
      SH
      File.chmod(0o755, java)
      config = Metanorma::Plugin::Plantuml::Config.new
      config.java_path = java
      Metanorma::Plugin::Plantuml.configuration = config

      expect(wrapper.available?).to be(true)
      expect(wrapper.available?).to be(true)
      expect(File.readlines(probe_log).size).to eq(1)
    end
  ensure
    Metanorma::Plugin::Plantuml.configuration = previous
    Ractor.current[wrapper::JAVA_AVAILABILITY_KEY] = nil
  end
end
