module Rbtris
  module CLI
    PROG = "rbtris"

    def self.usage
      <<~USAGE

        Usage: #{PROG} [options]

        Options:
         -d, --debug          debug mode (appends to ./.log)
         -l, --level <LEVEL>  game level (default=1). range from 1 to #{LEVEL_MAX}
         --rotation <MODE>    use 'Super' or 'Classic' rotation system
                              MODE can be 'super'(default) or 'classic'
         --lockdown <RULE>    Three rulesets -Infinite Placement, Extended, and Classic-
                              dictate the conditions for Lock Down.
                              RULE can be 'extended'(default), 'infinite', 'classic'
         --seed <SEED>        random seed to determine the order of pieces.
                              range from 1 to 4294967295.
         --theme <THEME>      color theme 'standard'(default), 'system'
         --no-color           don't display colors
         --no-beep            disable beep
         --hide-help          don't show help on start

         -h, --help     display this help and exit
         -V, --version  output version information and exit

        Version:
         #{VERSION}

      USAGE
    end

    def self.integer_arg?(str)
      !(str =~ /\A-?[0-9]+\z/).nil?
    end

    # Parses argv into `options`. Returns nil on success, or an exit status
    # after printing help, the version or an error.
    def self.parse(argv, options)
      i = 0
      while i < argv.length
        arg = argv[i]
        value = i + 1 < argv.length ? argv[i + 1] : ""
        has_value = i + 1 < argv.length
        case arg
        when "-d", "--debug"
          options.debug = true
          i += 1
        when "-l", "--level"
          return die_usage("option '#{arg}' requires an argument") unless has_value
          unless integer_arg?(value) && value.to_i >= 1 && value.to_i <= LEVEL_MAX
            return die_usage("invalid level '#{value}'")
          end
          options.starting_level = value.to_i
          i += 2
        when "--rotation"
          return die_usage("option '#{arg}' requires an argument") unless has_value
          if value == "classic"
            options.classic_rotation = true
          elsif value == "super"
            options.classic_rotation = false
          else
            return die_usage("unrecognized rotation mode '#{value}'")
          end
          i += 2
        when "--lockdown"
          return die_usage("option '#{arg}' requires an argument") unless has_value
          if value == "extended"
            options.lockdown_rule = LOCKDOWN_RULE_EXTENDED
          elsif value == "infinite"
            options.lockdown_rule = LOCKDOWN_RULE_INFINITE
          elsif value == "classic"
            options.lockdown_rule = LOCKDOWN_RULE_CLASSIC
          else
            return die_usage("unrecognized lockdown rule '#{value}'")
          end
          i += 2
        when "--seed"
          return die_usage("option '#{arg}' requires an argument") unless has_value
          unless integer_arg?(value) && value.to_i >= 1 && value.to_i <= Rng::MASK32
            return die_usage("invalid seed '#{value}'")
          end
          options.seed = value.to_i
          i += 2
        when "--theme"
          return die_usage("option '#{arg}' requires an argument") unless has_value
          unless value == "system" || value == "standard"
            return die_usage("unrecognized color theme '#{value}'")
          end
          options.theme = value
          i += 2
        when "--no-beep"
          options.beep = false
          i += 1
        when "--no-color"
          options.color = false
          i += 1
        when "--hide-help"
          options.help = false
          i += 1
        when "-h", "--help"
          STDOUT.write(usage)
          return 0
        when "-V", "--version"
          STDOUT.write("#{VERSION}\n")
          return 0
        else
          return die_usage("unrecognized option '#{arg}'")
        end
      end
      nil
    end

    def self.die_usage(message)
      STDERR.write("#{PROG}: #{message}\n")
      STDERR.write(usage)
      1
    end

    def self.run(argv)
      options = Options.new
      status = parse(argv, options)
      return status unless status.nil?

      unless STDIN.tty? && STDOUT.tty?
        STDERR.write("#{PROG}: needs an interactive terminal\n")
        return 1
      end
      # MRI on Windows has neither stty nor a non-blocking read of the
      # console; the native build sets the console itself.
      if RUBY_ENGINE == "ruby" && RUBY_PLATFORM.match?(/mswin|mingw/)
        STDERR.write("#{PROG}: on Windows, use the native build: " \
                     "https://github.com/eggplants/rbtris/releases\n")
        return 1
      end

      input = Input.new
      term = Terminal.new(input)
      term.log("=== Debug mode enabled ===") if options.debug
      game = Game.new(options, term)

      term.enter
      begin
        play(game, term, input)
        term.wait_enter if game.gameover && !term.interrupted
      ensure
        term.leave(term.interrupted ? "Abort" : "Quit")
      end
      term.interrupted ? 130 : 0
    end

    # The controller loop: wait for a key or the next timer, then act.
    def self.play(game, term, input)
      game.start
      while game.running && !term.interrupted
        deadline = game.next_deadline
        timeout = 1.0
        if deadline >= 0
          timeout = deadline - term.now
          timeout = 0.0 if timeout < 0
          timeout = 1.0 if timeout > 1.0
        end

        bytes = term.wait_input(timeout)
        if bytes.nil?
          game.command(QUIT) # stdin closed
        else
          bytes.each_char do |ch|
            cmd = input.feed(ch, game.capture)
            if cmd == ABORT
              term.interrupt!
            elsif cmd != NO_COMMAND && game.running
              game.command(cmd)
            end
          end
        end
        game.run_timers(term.now)
        game.flush_screen
      end
    end
  end
end
