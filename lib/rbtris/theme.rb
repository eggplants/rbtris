module Rbtris
  # Escape sequences for one color theme. Border and flash keep the terminal's
  # default colors so the game suits dark and light terminals alike.
  class Theme
    attr_reader :score, :help, :border, :flash, :hold

    def initialize(name)
      @piece = []
      @ghost = []
      if name == "system"
        @score = sgr("32;49")
        @help = sgr("33;49")
        @hold = sgr("90;100")
        add_piece("36;46", "36;49") # I: cyan
        add_piece("34;44", "34;49") # J: blue
        add_piece("91;101", "91;49") # L: bright red
        add_piece("33;43", "33;49") # O: yellow
        add_piece("32;42", "32;49") # S: green
        add_piece("35;45", "35;49") # T: magenta
        add_piece("31;41", "31;49") # Z: red
      else
        @score = sgr("38;5;70;49")
        @help = sgr("38;5;220;49")
        @hold = sgr("38;5;245;48;5;245")
        add_piece("38;5;39;48;5;39", "38;5;39;49") # I: light blue
        add_piece("38;5;25;48;5;25", "38;5;25;49") # J: dark blue
        add_piece("38;5;208;48;5;208", "38;5;208;49") # L: orange
        add_piece("38;5;220;48;5;220", "38;5;220;49") # O: yellow
        add_piece("38;5;70;48;5;70", "38;5;70;49") # S: green
        add_piece("38;5;90;48;5;90", "38;5;90;49") # T: purple
        add_piece("38;5;160;48;5;160", "38;5;160;49") # Z: red
      end
      @border = sgr("39;49")
      @flash = sgr("39;49")
      @empty = sgr("39;49")
    end

    # Color of a cell of piece type `type`; EMPTY gives the default colors.
    def piece(type)
      return @empty if type == EMPTY
      @piece[order(type)]
    end

    def ghost(type)
      return @empty if type == EMPTY
      @ghost[order(type)]
    end

    private

    def sgr(codes)
      "#{ESC}[#{codes}m"
    end

    def add_piece(cell, ghost)
      @piece << sgr(cell)
      @ghost << sgr(ghost)
    end

    # Themes list the pieces as I J L O S T Z.
    def order(type)
      case type
      when I_PIECE then 0
      when J_PIECE then 1
      when L_PIECE then 2
      when O_PIECE then 3
      when S_PIECE then 4
      when T_PIECE then 5
      else 6
      end
    end
  end
end
