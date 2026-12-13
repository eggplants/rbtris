module Rbtris
  # Turns key bytes into commands. Like shtris it keeps the last 7 bytes and
  # matches on how they end, so escape sequences need no read timeout.
  class Input
    WINDOW = 7
    MODIFIED_ARROW = /\e\[1(;[0-9]{1,2}[A-D]?)?\z/

    def initialize
      @window = "-------"
      @stopped = false
    end

    # After Q or ESC ESC the reader stops, as shtris's reader does.
    def stopped?
      @stopped
    end

    # Feeds one byte. Returns a command, or NO_COMMAND. Ctrl-C (raw mode turns
    # off ISIG) always gives ABORT; other keys count only while `capture`.
    def feed(char, capture)
      return ABORT if char == "\x03"
      return NO_COMMAND if @stopped

      @window = @window[1..-1] + char
      @window = @window[-WINDOW, WINDOW] if @window.length > WINDOW
      return NO_COMMAND unless capture

      w = @window
      return NO_COMMAND if w =~ MODIFIED_ARROW

      if char == "4" || w.end_with?("\e[D")
        LEFT
      elsif char == "6" || w.end_with?("\e[C")
        RIGHT
      elsif "x159".include?(char) || w.end_with?("\e[A")
        ROTATE_CW
      elsif "z37".include?(char)
        ROTATE_CCW
      elsif char == "c" || char == "0"
        HOLD
      elsif char == "2" || w.end_with?("\e[B")
        SOFT_DROP
      elsif char == "8" || char == " "
        HARD_DROP
      elsif char == "\t" || w.end_with?("\eOP")
        PAUSE
      elsif char == "R"
        REFRESH_SCREEN
      elsif char == "C"
        TOGGLE_COLOR
      elsif char == "B"
        TOGGLE_BEEP
      elsif char == "H"
        TOGGLE_HELP
      elsif char == "Q" || w.end_with?("\e\e")
        @stopped = true
        QUIT
      else
        NO_COMMAND
      end
    end
  end
end
