#!/usr/bin/env ruby
# frozen_string_literal: true

# rbtris: a falling-block puzzle game for the terminal, ported from shtris.
# Runs on MRI (`ruby main.rb`) and compiles with Spinel
# (`spinel main.rb -o rbtris`), which is how `mise` installs it.

require_relative "lib/rbtris"

exit(Rbtris::CLI.run(ARGV))
