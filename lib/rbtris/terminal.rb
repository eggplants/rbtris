module Rbtris
  # The real host for Game: the terminal, the clock and the debug log.
  # Spinel has no IO#raw or IO.console, so the terminal mode goes through
  # stty, which works the same under MRI.
  class Terminal
    LOG = ".log"

    def initialize(input)
      @input = input
      @saved_stty = ""
      @interrupted = false
      @pending = +""
    end

    attr_reader :interrupted

    def interrupt!
      @interrupted = true
    end

    def now
      Process.clock_gettime(Process::CLOCK_MONOTONIC)
    end

    # Sleeps, but returns early on Ctrl-C. Other keys typed meanwhile are kept
    # for the next wait_input.
    def sleep(seconds)
      deadline = now + seconds
      until @interrupted
        left = deadline - now
        break if left <= 0
        next unless IO.select([STDIN], nil, nil, left)
        bytes = read_available
        break if bytes.nil?
        @pending << bytes
        @interrupted = true if bytes.include?("\x03")
      end
    end

    def write(str)
      STDOUT.write(str)
      STDOUT.flush
    end

    def log(msg)
      File.open(LOG, "a") { |f| f.puts(msg) }
    rescue StandardError
      nil
    end

    # Keys typed while input was released are dropped, as shtris's reader
    # does. Ctrl-C still counts.
    def discard_input
      bytes = @pending
      @pending = +""
      more = read_available
      bytes << more unless more.nil?
      bytes.each_char do |ch|
        @interrupted = true if @input.feed(ch, false) == ABORT
      end
    end

    # Waits up to `timeout` seconds for key bytes. Returns "" on timeout and
    # nil once stdin is closed.
    def wait_input(timeout)
      unless @pending.empty?
        bytes = @pending
        @pending = +""
        return bytes
      end
      timeout = 0.0 if timeout < 0
      ready = IO.select([STDIN], nil, nil, timeout)
      return "" unless ready
      bytes = read_available
      return nil if bytes.nil?
      bytes
    end

    def read_available
      out = +""
      begin
        loop do
          chunk = STDIN.read_nonblock(256)
          out << chunk
          break if chunk.length < 256
        end
      rescue IO::WaitReadable, Errno::EAGAIN
        nil
      rescue EOFError
        return nil if out.empty?
      end
      out
    end

    def enter
      @saved_stty = `stty -g 2>/dev/null`.chomp
      write("#{ESC}[?25l") # hide cursor
      write("#{ESC}[2J") # clear screen
      write("#{ESC}[#{ERRLOG_Y}H#{ESC}7") # save a cursor position below the game
      # No echo, no line buffering, no flow control; Ctrl-C arrives as a byte.
      system("stty -echo -icanon -ixon -isig time 0 min 1 2>/dev/null")
    end

    def leave(message)
      system("stty #{@saved_stty} 2>/dev/null") unless @saved_stty.empty?
      @saved_stty = ""
      write(exit_line(message))
      write("#{ESC}8") # restore cursor position
      write("#{ESC}[?25h") # show cursor
    end

    def exit_line(message)
      "#{ESC}[#{EXIT_ROW};1H#{ESC}[K> #{message}\n"
    end

    # After a game over: wait for Enter, so keys typed in a hurry do not
    # spill into the shell.
    def wait_enter
      write(exit_line("Press enter to continue ..."))
      loop do
        bytes = wait_input(1.0)
        return if bytes.nil?
        bytes.each_char do |ch|
          return if ch == "\n" || ch == "\r"
          if ch == "\x03"
            @interrupted = true
            return
          end
        end
      end
    end
  end
end
