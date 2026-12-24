# frozen_string_literal: true

# Ractor smoke-test harness for metanorma-plugin-* gems.
#
# A plugin is Ractor-ready when a worker Ractor — one that owns nothing but
# frozen, shareable input — can run the plugin's own entry point and produce
# the same output the main Ractor produces. Copy this file into another
# plugin gem's spec/support/ and require it from spec_helper to get the
# same check there.
#
# == How to use it
#
# Define one module per plugin under test whose methods are the plugin paths
# to exercise. Each method takes the shareable payload and returns a plain
# value (a String, Array, Hash of scalars); it must be defined with `def`
# in a module or class body, not with `define_method`, and it must not
# capture anything from the spec:
#
#   module PlantumlRactorProbe
#     def self.generate(payload)
#       Metanorma::Plugin::Plantuml::Wrapper.generate(payload, format: "png")
#     end
#   end
#
#   RSpec.describe "in a worker Ractor" do
#     include RactorPluginSmoke
#
#     it "generates a diagram" do
#       result = in_worker(PlantumlRactorProbe, :generate, shareable(DIAGRAM))
#       expect(result[:ok]).to be true
#     end
#   end
#
# The module is handed to the worker as an argument, so the Ractor block
# captures nothing but its own parameters: a block written in the spec would
# capture the example group, and Ractor refuses to isolate it.
#
# == Why the operation runs through a module and not a block
#
# Ractor.new can only isolate a block whose self and captured environment
# are shareable. A block written inside an RSpec example is neither, so
# `in_worker { ... }` is impossible. Methods, unlike Procs, are global: a
# worker may call any method as long as its arguments are shareable and the
# method touches no class ivar or unsealed constant. Routing through a
# module keeps the harness honest — anything the worker cannot reach raises
# Ractor::IsolationError, which is exactly what the specs must catch.
#
# == What a failing run looks like
#
# An exception raised in the worker is returned as
#   { ok: false, error_class: "Ractor::IsolationError", error_message: "..." }
# so the spec can assert on the class of the failure rather than on a bare
# Ractor::RemoteError. Failure to move a value across the boundary at all
# (an unshareable argument, for instance) raises right here in the main
# Ractor, since that is a harness misuse and not a plugin finding.
module RactorPluginSmoke
  # The harness's own result shape. Returned to the main Ractor, so it holds
  # only copyable scalars.
  Result = Struct.new(:ok, :value, :error_class, :error_message,
                      keyword_init: true)

  class << self
    # Runs +operation+ (a method name) on +probe+ (a Module) inside a
    # non-main Ractor, handing it +payload+.
    #
    # The payload is checked for shareability before the Ractor starts: a
    # copied payload would silently give the worker its own object and hide
    # exactly the aliasing a plugin must be able to cope with.
    def run(probe, operation, payload = nil)
      unless Ractor.shareable?(probe)
        raise ArgumentError, "#{probe} is not shareable; use a Module or Class"
      end

      Ractor.new([probe, operation, payload]) do |(mod, op, data)|
        begin
          [true, mod.public_send(op, data), nil, nil]
        rescue StandardError => e
          [false, nil, e.class.name, e.message]
        end
      end
    end

    # Reads a Ractor's result on every Ruby that supports Ractors.
    # Ractor#value exists from Ruby 3.4 and Ractor#take before it.
    def resolve(ractor)
      ractor.respond_to?(:value) ? ractor.value : ractor.take
    end
  end

  # Runs +operation+ on +probe+ in a worker Ractor and returns a Result.
  # Fails the example when the payload is not shareable.
  def in_worker(probe, operation, payload = nil)
    raw = RactorPluginSmoke.run(probe, operation, payload)
    ok, value, error_class, error_message = RactorPluginSmoke.resolve(raw)

    RactorPluginSmoke::Result.new(
      ok: ok, value: value,
      error_class: error_class, error_message: error_message
    )
  end

  # Freezes +object+ deeply enough to cross the Ractor boundary, and asserts
  # that it did: the whole point of the harness is that the worker reads the
  # caller's object, not a copy.
  def shareable(object)
    Ractor.make_shareable(object)
  ensure
    expect(Ractor.shareable?(object)).to be(true), \
           "expected #{object.inspect} to be shareable"
  end

  # Asserts that a worker reached the plugin and got +expected+ back.
  def expect_worker_value(probe, operation, payload, expected)
    result = in_worker(probe, operation, payload)
    expect(result.error_class).to be_nil, \
           "worker raised #{result.error_class}: #{result.error_message}"
    expect(result.value).to eq(expected)
  end
end
