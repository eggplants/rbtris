# frozen_string_literal: true

require_relative "lib/rbtris/version"

Gem::Specification.new do |spec|
  spec.name = "rbtris"
  spec.version = Rbtris::VERSION
  spec.authors = ["eggplants"]
  spec.email = ["w10776e8w@yahoo.co.jp"]

  spec.summary = "A falling-block puzzle game for the terminal, ported from shtris"
  spec.description = "rbtris is a Ruby port of shtris, a falling-block puzzle game for the terminal. " \
                     "It uses nothing but the Ruby standard library, and also compiles to a native binary with Spinel."
  spec.homepage = "https://github.com/eggplants/rbtris"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 3.3"

  spec.metadata["source_code_uri"] = spec.homepage
  spec.metadata["changelog_uri"] = "#{spec.homepage}/releases"
  spec.metadata["bug_tracker_uri"] = "#{spec.homepage}/issues"
  spec.metadata["rubygems_mfa_required"] = "true"

  # An allow-list, not `git ls-files` minus a deny-list: the repository also holds
  # main.rb (the Spinel entry point), mise.toml, test/ and .github/, which must not ship.
  spec.files = Dir.chdir(__dir__) do
    Dir.glob("lib/**/*.rb") + %w[exe/rbtris LICENSE README.md]
  end
  spec.bindir = "exe"
  spec.executables = ["rbtris"]
  spec.require_paths = ["lib"]

  spec.add_development_dependency "rake", "~> 13.0"
end
