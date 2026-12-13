module Rbtris
  # Game options, as parsed from the command line.
  class Options
    attr_accessor :starting_level, :classic_rotation, :lockdown_rule, :seed,
                  :theme, :beep, :color, :help, :debug

    def initialize
      @starting_level = 1
      @classic_rotation = false
      @lockdown_rule = LOCKDOWN_RULE_EXTENDED
      @seed = 0
      @theme = "standard"
      @beep = true
      @color = true
      @help = true
      @debug = false
    end
  end

  # The game: playfield, pieces, scoring, timers and drawing. Drawing goes to
  # a buffer that the host flushes; the host also supplies the clock, sleeps
  # and the input handling around line-clear animations.
  #
  # shtris runs a ticker, a lock down timer and a key reader as processes
  # that signal a controller. Here the ticker and the lock down timer are
  # deadlines the host waits on, and STOP/CONT become pause/resume.
  class Game
    attr_reader :score, :level, :goal, :lines_completed, :combo_counter,
                :last_actions, :current_piece, :current_x, :current_y,
                :current_rotation, :hold_queue, :next_queue, :gameover,
                :running, :perfect_clear, :b2b_sequence_continues, :capture,
                :lock_phase, :seed

    def initialize(options, host)
      @options = options
      @host = host
      @theme = Theme.new(options.theme)
      @no_color = !options.color
      @beep_on = options.beep
      @help_on = options.help
      @lockdown_rule = options.lockdown_rule
      @classic_rotation = options.classic_rotation
      @starting_level = options.starting_level

      @seed = options.seed
      @seed = Rng.random_seed if @seed == 0
      @rng = Rng.new(@seed)

      @buffer = +""
      @field = Array.new(BUFFER_ZONE_Y + 1) { Array.new(PLAYFIELD_W, EMPTY) }
      @next_queue = []
      @hold_queue = EMPTY
      @bag = []

      @b2b_sequence_continues = false
      @lock_phase = false
      @combo_counter = -1
      @last_actions = ""
      @perfect_clear = false
      @completed_lines = []

      @score = 0
      @level = 0
      @goal = 0
      @lines_completed = 0
      @already_hold = false
      @running = true
      @manipulation_counter = 0
      @lowest_line = START_Y
      @current_tspin = ACTION_NONE
      @lands_on = false
      @pause = false
      @gameover = false
      @capture = false

      @current_piece = EMPTY
      @current_x = START_X
      @current_y = START_Y
      @current_rotation = NORTH

      @ghost_piece = EMPTY
      @ghost_x = 0
      @ghost_y = 0
      @ghost_rotation = NORTH

      # Ticker: drops the piece one row per FALL_SPEED[@ticker_level].
      @ticker_level = 0
      @ticker_running = false
      @ticker_remaining = FALL_SPEED[1]
      @ticker_deadline = 0.0

      # Lock down timer
      @lock_armed = false
      @lock_running = false
      @lock_remaining = LOCKDOWN_DELAY
      @lock_deadline = 0.0
    end

    # ---- host interface -------------------------------------------------

    # Sets up the playfield and the queues without drawing or waiting.
    def setup
      debug("seed: #{@seed}")
      free_playfield(0)
      i = 0
      while i < NEXT_MAX
        feed_next_queue
        i += 1
      end
      reset_level
    end

    # shtris's init: draw the screen, count down, then deal the first piece.
    def start
      setup
      clear_screen
      redraw_screen
      ready
      wakeup_ticker
      capture_input
      redraw_playfield
      get_next
      flush_screen
    end

    def take_output
      out = @buffer
      @buffer = +""
      out
    end

    # Runs one command, as shtris's controller does.
    def command(cmd)
      return if @pause && cmd != PAUSE

      case cmd
      when QUIT then quit
      when RIGHT then move_right
      when LEFT then move_left
      when ROTATE_CW then rotate_cw
      when ROTATE_CCW then rotate_ccw
      when FALL then fall
      when SOFT_DROP then soft_drop
      when HARD_DROP then hard_drop
      when HOLD then hold_piece
      when REFRESH_SCREEN then refresh_screen
      when TOGGLE_BEEP then toggle_beep
      when TOGGLE_COLOR then toggle_color
      when TOGGLE_HELP then toggle_help
      when LOCKDOWN then lockdown
      when PAUSE then toggle_pause
      end
    end

    # The time of the next timer event, or -1.0 if none is running.
    def next_deadline
      t = -1.0
      t = @ticker_deadline if @ticker_running
      if @lock_running && @lock_armed && (t < 0 || @lock_deadline < t)
        t = @lock_deadline
      end
      t
    end

    # Fires the timers that are due, oldest first.
    def run_timers(now)
      while @running
        tick = @ticker_running && now >= @ticker_deadline
        lock = @lock_running && @lock_armed && now >= @lock_deadline
        break unless tick || lock

        if lock && (!tick || @lock_deadline <= @ticker_deadline)
          @lock_armed = false
          command(LOCKDOWN)
        else
          @ticker_deadline = now + FALL_SPEED[ticker_speed_level]
          command(FALL)
        end
      end
    end

    # Returns the playfield cell at (x, y); (0, 0) is bottom left.
    def cell(x, y)
      @field[y][x]
    end

    def set_cell(x, y, type)
      @field[y][x] = type
    end

    # Puts `type` in play at (x, y) facing `rotation`, for tests.
    def place_piece(type, x, y, rotation)
      @current_piece = type
      @current_x = x
      @current_y = y
      @current_rotation = rotation
    end

    # ---- timers -----------------------------------------------------------

    def ticker_speed_level
      lv = @ticker_level
      lv = 1 if lv < 1
      lv = LEVEL_MAX if lv > LEVEL_MAX
      lv
    end

    def wakeup_ticker
      return if @ticker_running
      @ticker_running = true
      @ticker_deadline = @host.now + @ticker_remaining
    end

    def stop_ticker
      return unless @ticker_running
      @ticker_running = false
      rem = @ticker_deadline - @host.now
      rem = 0.0 if rem < 0
      @ticker_remaining = rem
    end

    def wakeup_lockdown_timer
      return if @lock_running
      @lock_running = true
      @lock_deadline = @host.now + @lock_remaining
    end

    def restart_lockdown_timer
      @lock_armed = true
      @lock_remaining = LOCKDOWN_DELAY
      @lock_deadline = @host.now + LOCKDOWN_DELAY
    end

    def stop_lockdown_timer
      return unless @lock_running
      @lock_running = false
      rem = @lock_deadline - @host.now
      rem = 0.0 if rem < 0
      @lock_remaining = rem
    end

    def capture_input
      @host.discard_input
      @capture = true
    end

    def release_input
      @capture = false
    end

    # ---- drawing primitives ---------------------------------------------

    def puts_screen(str)
      @buffer << str
    end

    def flush_screen
      return if @buffer.empty?
      @host.write(take_output)
    end

    def xyprint(x, y, str)
      @buffer << "#{ESC}[#{y};#{x}H#{str}"
    end

    def clear_screen
      @buffer << "#{ESC}[H#{ESC}[2J"
    end

    def set_color(color)
      return if @no_color
      @buffer << color
    end

    def set_piece_color(type)
      set_color(@theme.piece(type))
    end

    def set_ghost_color(type)
      set_color(@theme.ghost(type))
    end

    def reset_colors
      @buffer << "#{ESC}[m"
    end

    def set_bold
      @buffer << "#{ESC}[1m"
    end

    def set_underline
      @buffer << "#{ESC}[4m"
    end

    def set_reverse
      @buffer << "#{ESC}[7m"
    end

    def beep
      return unless @beep_on
      @buffer << BEL
    end

    def debug(msg)
      return unless @options.debug
      @host.log(msg)
    end

    # ---- levels and queues ------------------------------------------------

    def reset_level
      @level = 0
      @goal = 0
      @lines_completed = 0
      increment_level while @level < @starting_level
      @ticker_level = @starting_level
      @ticker_remaining = FALL_SPEED[ticker_speed_level] unless @ticker_running
    end

    def level_up
      increment_level
      @ticker_level += 1 if @level < LEVEL_MAX
    end

    # The Variable Goal System: 5 more lines for each level.
    def increment_level
      @level += 1
      @goal += @level * 5
    end

    def fill_bag
      @bag = @rng.shuffle([O_PIECE, I_PIECE, T_PIECE, L_PIECE, J_PIECE, S_PIECE, Z_PIECE])
    end

    def feed_next_queue
      fill_bag if @bag.empty?
      @next_queue << @bag.shift
    end

    def get_next
      generate_piece(@next_queue[0])
      gameover_now unless new_piece_location_ok(@current_x, @current_y)
      show_current

      clear_next
      @next_queue.shift
      feed_next_queue
      show_next
    end

    def hold_piece
      # A piece must lock down between holds.
      return if @already_hold
      @already_hold = true

      clear_current
      clear_ghost

      if @hold_queue == EMPTY
        @hold_queue = @current_piece
        get_next
        show_hold
        return
      end
      clear_hold

      held = @hold_queue
      @hold_queue = @current_piece
      generate_piece(held)
      show_hold
    end

    def generate_piece(type)
      @current_piece = type
      @current_rotation = NORTH
      @current_x = START_X
      @current_y = START_Y + 1 # so that update_location sees a new lowest line
      @lowest_line = @current_y
      @lands_on = false
      update_location(START_X, START_Y, false)

      @current_tspin = ACTION_NONE
      show_ghost(nil)
    end

    # ---- rules ------------------------------------------------------------

    def what_type_tspin(pos_x, pos_y, rotation, rpoint)
      # Rotation point 5 into the slot is always a full T-Spin.
      return ACTION_TSPIN if rpoint >= 5

      sides = T_SIDES[rotation]
      touched = [false, false, false, false]
      i = 0
      while i < 4
        sx = pos_x + sides[i * 2]
        sy = pos_y - sides[i * 2 + 1]
        touched[i] = if sx < 0 || sx >= PLAYFIELD_W || sy < 0
                       true
                     else
                       @field[sy][sx] != EMPTY
                     end
        i += 1
      end
      a = touched[0]
      b = touched[1]
      c = touched[2]
      d = touched[3]

      return ACTION_TSPIN if a && b && (c || d)
      return ACTION_MINI_TSPIN if c && d && (a || b)
      ACTION_NONE
    end

    def new_piece_location_ok(x_test, y_test)
      minos = MINOS[@current_piece][@current_rotation]
      i = 0
      while i < 8
        x = x_test + minos[i]
        y = y_test - minos[i + 1]
        return false if y < 0 || x < 0 || x >= PLAYFIELD_W
        return false if y <= BUFFER_ZONE_Y && @field[y][x] != EMPTY
        i += 2
      end
      true
    end

    def flatten_playfield
      minos = MINOS[@current_piece][@current_rotation]
      i = 0
      while i < 8
        x = @current_x + minos[i]
        y = @current_y - minos[i + 1]
        @field[y][x] = @current_piece if y <= BUFFER_ZONE_Y
        i += 2
      end
    end

    def line_completed?(y)
      row = @field[y]
      x = 0
      while x < PLAYFIELD_W
        return false if row[x] == EMPTY
        x += 1
      end
      true
    end

    # Clears the full rows in y_min..y_max and moves the rows above down.
    def process_complete_lines(y_min, y_max)
      @completed_lines = []
      @perfect_clear = false
      y = y_min
      y = 0 if y < 0
      while y <= y_max
        @completed_lines << y if line_completed?(y)
        y += 1
      end
      return if @completed_lines.empty?

      @perfect_clear = true if @completed_lines[0] == 0

      pending = @completed_lines[1..-1]
      y = @completed_lines[0]
      yi = y
      while y < BUFFER_ZONE_Y
        y += 1
        if !pending.empty? && pending[0] == y
          pending.shift
          next
        end
        x = 0
        while x < PLAYFIELD_W
          c = @field[y][x]
          @field[yi][x] = c
          @perfect_clear = false if c != EMPTY
          x += 1
        end
        yi += 1
      end
      free_playfield(yi)
    end

    def what_action(lines)
      action = ACTION_NONE
      action = ACTION_SINGLE if lines == 1
      action = ACTION_DOUBLE if lines == 2
      action = ACTION_TRIPLE if lines == 3
      action = ACTION_QUAD if lines == 4

      if @current_piece == T_PIECE
        if @current_tspin == ACTION_TSPIN
          action = case action
                   when ACTION_SINGLE then ACTION_TSPIN_SINGLE
                   when ACTION_DOUBLE then ACTION_TSPIN_DOUBLE
                   when ACTION_TRIPLE then ACTION_TSPIN_TRIPLE
                   when ACTION_NONE then ACTION_TSPIN
                   else action
                   end
        elsif @current_tspin == ACTION_MINI_TSPIN
          action = case action
                   when ACTION_SINGLE then ACTION_MINI_TSPIN_SINGLE
                   when ACTION_DOUBLE then ACTION_MINI_TSPIN_DOUBLE
                   when ACTION_NONE then ACTION_MINI_TSPIN
                   else action
                   end
        end
      end
      action
    end

    def process_fallen_piece
      clear_perfect_clear if @perfect_clear
      flatten_playfield

      process_complete_lines(@current_y - 4, @current_y)
      lines = @completed_lines
      action = what_action(lines.length)

      draw_action(true) if update_score_on_completion(action)

      flash_current
      flush_screen
      @host.sleep(0.03)

      show_current
      draw_action(false)
      flush_screen

      return if action == ACTION_NONE || action == ACTION_MINI_TSPIN || action == ACTION_TSPIN

      release_input
      beep

      flash_perfect_clear if @perfect_clear
      flash_line(lines)
      flush_screen
      @host.sleep(0.045)

      draw_perfect_clear if @perfect_clear
      clear_line(lines)
      flush_screen
      @host.sleep(0.5)

      capture_input
      redraw_playfield
      draw_perfect_clear if @perfect_clear
    end

    def update_score_on_drop(action, lines)
      factor = SCORE_FACTOR[action]
      @score += action == ACTION_HARD_DROP ? factor * lines : factor

      set_bold
      set_color(@theme.score)
      xyprint(SCORE_X + 1, SCORE_Y + 1, @score.to_s)
      reset_colors
    end

    # Returns true if the actions shown on the left changed.
    def update_score_on_completion(action)
      factor = SCORE_FACTOR[action]
      score_to_add = 0
      lines_to_add = 0
      updated = false
      new_combo = @combo_counter
      label = ""

      # Only a Single, Double or Triple breaks a Back-to-Back sequence.
      case action
      when ACTION_SINGLE then label = "::Single:"
      when ACTION_DOUBLE then label = "::Double:"
      when ACTION_TRIPLE then label = "::Triple:"
      when ACTION_QUAD then label = "::Quad:"
      when ACTION_MINI_TSPIN then label = "::Mini T-Spin:"
      when ACTION_MINI_TSPIN_SINGLE then label = "::Mini T-Spin: Single"
      when ACTION_MINI_TSPIN_DOUBLE then label = "::Mini T-Spin: Double"
      when ACTION_TSPIN then label = "::T-Spin:"
      when ACTION_TSPIN_SINGLE then label = "::T-Spin: Single"
      when ACTION_TSPIN_DOUBLE then label = "::T-Spin: Double"
      when ACTION_TSPIN_TRIPLE then label = "::T-Spin: Triple"
      end

      if action != ACTION_NONE
        score_to_add = @level * factor
        lines_to_add = factor / 100
        @last_actions = label
        updated = true
      end

      if action == ACTION_SINGLE || action == ACTION_DOUBLE || action == ACTION_TRIPLE
        @b2b_sequence_continues = false
      end

      new_combo = if action == ACTION_NONE || action == ACTION_MINI_TSPIN || action == ACTION_TSPIN
                    -1
                  else
                    @combo_counter + 1
                  end

      # The first clear of a Back-to-Back sequence gets no bonus.
      if action == ACTION_QUAD || action == ACTION_TSPIN_SINGLE || action == ACTION_TSPIN_DOUBLE ||
         action == ACTION_TSPIN_TRIPLE || action == ACTION_MINI_TSPIN_SINGLE
        if @b2b_sequence_continues
          score_to_add += score_to_add / 2
          lines_to_add += lines_to_add / 2
          @last_actions = @last_actions + "::Back-to-Back"
          updated = true
        end
        @b2b_sequence_continues = true
      end

      if @perfect_clear
        if action == ACTION_SINGLE
          score_to_add += SCORE_FACTOR_SINGLE_LINE_PERFECT_CLEAR * @level
        elsif action == ACTION_DOUBLE || action == ACTION_MINI_TSPIN_DOUBLE || action == ACTION_TSPIN_DOUBLE
          score_to_add += SCORE_FACTOR_DOUBLE_LINE_PERFECT_CLEAR * @level
        elsif action == ACTION_TRIPLE || action == ACTION_TSPIN_TRIPLE
          score_to_add += SCORE_FACTOR_TRIPLE_LINE_PERFECT_CLEAR * @level
        elsif action == ACTION_QUAD
          score_to_add += SCORE_FACTOR_QUAD_PERFECT_CLEAR * @level
        end
      end

      if new_combo != @combo_counter
        @combo_counter = new_combo
        # drop the first field (the REN line)
        idx = @last_actions.index(":")
        @last_actions = idx ? @last_actions[(idx + 1)..-1] : ""
        if @combo_counter > 0
          score_to_add += SCORE_FACTOR_COMBO * @combo_counter * @level
          @last_actions = "#{@combo_counter} REN:#{@last_actions}"
        else
          @last_actions = ":#{@last_actions}"
        end
      end

      @score += score_to_add
      @lines_completed += lines_to_add
      level_up if @lines_completed >= @goal

      draw_score
      updated
    end

    def update_location(new_x, new_y, rotated)
      lowest = new_y - LOWEST[@current_piece][@current_rotation]
      if lowest < @lowest_line
        # fell below the lowest row reached so far
        @manipulation_counter = 0
        @lock_phase = false
        @lowest_line = lowest
      end

      if @perfect_clear && new_y - 4 < PLAYFIELD_H / 2
        @perfect_clear = false
        clear_perfect_clear
      end

      if !new_piece_location_ok(new_x, new_y - 1)
        if rotated || !@lands_on
          @lands_on = true
          if !@lock_phase
            wakeup_lockdown_timer
            restart_lockdown_timer
            @lock_phase = true
          else
            wakeup_lockdown_timer
          end
          # Out of moves: lock down on the first surface touched.
          lockdown unless can_manipulate
        end
      else
        stop_lockdown_timer if @lands_on # lifted off the surface
        @lands_on = false
      end

      @current_x = new_x
      @current_y = new_y
    end

    def on_manipulation
      if @lockdown_rule == LOCKDOWN_RULE_INFINITE
        restart_lockdown_timer if @lock_phase
      elsif @lockdown_rule == LOCKDOWN_RULE_EXTENDED
        if @manipulation_counter < LOCKDOWN_ALLOWED_MANIPULATIONS
          @manipulation_counter += 1
          if @manipulation_counter == LOCKDOWN_ALLOWED_MANIPULATIONS
            lockdown
          elsif @lock_phase
            restart_lockdown_timer
          end
        end
      end
    end

    def can_manipulate
      return false if @lockdown_rule == LOCKDOWN_RULE_EXTENDED &&
                      @manipulation_counter >= LOCKDOWN_ALLOWED_MANIPULATIONS
      true
    end

    def move_piece(new_x, new_y)
      return false unless new_piece_location_ok(new_x, new_y)
      clear_current
      update_location(new_x, new_y, false)
      update_ghost
      show_current
      true
    end

    # Lock Out: the whole piece locked above the visible playfield.
    def lockout?
      minos = MINOS[@current_piece][@current_rotation]
      i = 0
      while i < 8
        return false if @current_y - minos[i + 1] < PLAYFIELD_H
        i += 2
      end
      true
    end

    def lockdown
      return unless @lock_phase
      return if new_piece_location_ok(@current_x, @current_y - 1)

      @lock_phase = false

      stop_ticker
      stop_lockdown_timer

      process_fallen_piece

      if lockout?
        gameover_now
        return
      end

      get_next
      if @already_hold
        @already_hold = false
        show_hold
      end

      wakeup_ticker
    end

    def toggle_pause
      if @pause
        release_input
        ready
        capture_input

        redraw_playfield
        show_ghost(nil)
        show_current
        show_next
        show_hold
        @pause = false
        wakeup_ticker
        wakeup_lockdown_timer if @lock_phase
        return
      end

      stop_ticker
      stop_lockdown_timer if @lock_phase
      draw_pause
      clear_next
      clear_hold
      @pause = true
    end

    def rotate_classic(direction)
      old_rotation = @current_rotation
      new_rotation = (old_rotation + direction + 4) % 4
      @current_rotation = new_rotation
      if new_piece_location_ok(@current_x, @current_y)
        if @current_piece == T_PIECE
          @current_tspin = what_type_tspin(@current_x, @current_y, new_rotation, 0)
        end
        @current_rotation = old_rotation
        clear_current
        @current_rotation = new_rotation
        update_ghost
        show_current
        return true
      end
      @current_rotation = old_rotation
      false
    end

    def rotate_super(direction)
      old_rotation = @current_rotation
      new_rotation = (old_rotation + direction + 4) % 4
      @current_rotation = new_rotation

      shifts = RSHIFTS[@current_piece][old_rotation]
      offset = direction == 1 ? 2 : 0
      point = 0
      while point < 5
        sx = shifts[point * 4 + offset]
        sy = shifts[point * 4 + offset + 1]
        if sx != SKIP
          new_x = @current_x + sx
          new_y = @current_y + sy
          if new_piece_location_ok(new_x, new_y)
            if @current_piece == T_PIECE
              @current_tspin = what_type_tspin(new_x, new_y, new_rotation, point + 1)
            end
            @current_rotation = old_rotation
            clear_current
            @current_rotation = new_rotation
            update_location(new_x, new_y, true)
            update_ghost
            show_current
            return true
          end
        end
        point += 1
      end

      @current_rotation = old_rotation
      false
    end

    def rotate(direction)
      @classic_rotation ? rotate_classic(direction) : rotate_super(direction)
    end

    def move_right
      return unless can_manipulate
      on_manipulation if move_piece(@current_x + 1, @current_y)
    end

    def move_left
      return unless can_manipulate
      on_manipulation if move_piece(@current_x - 1, @current_y)
    end

    def rotate_cw
      return unless can_manipulate
      on_manipulation if rotate(1)
    end

    def rotate_ccw
      return unless can_manipulate
      on_manipulation if rotate(-1)
    end

    def fall
      move_piece(@current_x, @current_y - 1)
    end

    def soft_drop
      update_score_on_drop(ACTION_SOFT_DROP, 0) if move_piece(@current_x, @current_y - 1)
    end

    # Rows the piece at (x, y) can fall.
    def drop_distance(x, y)
      steps = 1
      steps += 1 while new_piece_location_ok(x, y - steps)
      steps - 1
    end

    def hard_drop
      steps = drop_distance(@current_x, @current_y)
      update_score_on_drop(ACTION_HARD_DROP, steps)
      move_piece(@current_x, @current_y - steps)
      lockdown # a hard drop locks down at once
    end

    # ---- drawing ------------------------------------------------------------

    def redraw_playfield
      last = -1
      y = 0
      while y < PLAYFIELD_H
        xyprint(PLAYFIELD_X, PLAYFIELD_Y + PLAYFIELD_H - y - 1, "")
        x = 0
        while x < PLAYFIELD_W
          c = @field[y][x]
          if c != last
            last = c
            set_piece_color(c)
          end
          puts_screen(c == EMPTY ? EMPTY_CELL : FILLED_CELL)
          x += 1
        end
        y += 1
      end
      reset_colors
    end

    # Draws a piece at screen position (posx, posy).
    def draw_piece(posx, posy, type, rotation, content)
      minos = MINOS[type][rotation]
      i = 0
      while i < 8
        xyprint(posx + minos[i] * 2, posy + minos[i + 1], content)
        i += 2
      end
    end

    # Draws a piece at playfield position (posx, posy), clipped to the field.
    def draw_playfield_piece(posx, posy, type, rotation, content)
      minos = MINOS[type][rotation]
      i = 0
      while i < 8
        x = posx + minos[i]
        y = PLAYFIELD_H - 1 - posy + minos[i + 1]
        if y >= 0 && y < PLAYFIELD_H && x >= 0 && x < PLAYFIELD_W
          xyprint(PLAYFIELD_X + x * 2, PLAYFIELD_Y + y, content)
        end
        i += 2
      end
    end

    def show_current
      set_piece_color(@current_piece)
      draw_playfield_piece(@current_x, @current_y, @current_piece, @current_rotation, FILLED_CELL)
      reset_colors
    end

    def flash_current
      set_reverse
      set_color(@theme.flash)
      draw_playfield_piece(@current_x, @current_y, @current_piece, @current_rotation, DRY_CELL)
      reset_colors
    end

    def clear_current
      draw_playfield_piece(@current_x, @current_y, @current_piece, @current_rotation, EMPTY_CELL)
    end

    # Draws the ghost under the current piece; `y` skips the drop search.
    def show_ghost(y)
      @ghost_y = y.nil? ? @current_y - drop_distance(@current_x, @current_y) : y
      @ghost_piece = @current_piece
      @ghost_x = @current_x
      @ghost_rotation = @current_rotation

      set_ghost_color(@current_piece)
      draw_playfield_piece(@ghost_x, @ghost_y, @ghost_piece, @ghost_rotation, GHOST_CELL)
      reset_colors
    end

    def clear_ghost
      return if @ghost_piece == EMPTY
      draw_playfield_piece(@ghost_x, @ghost_y, @ghost_piece, @ghost_rotation, EMPTY_CELL)
    end

    def update_ghost
      new_y = @current_y - drop_distance(@current_x, @current_y)
      return if @ghost_x == @current_x && @ghost_y == new_y &&
                @ghost_piece == @current_piece && @ghost_rotation == @current_rotation

      clear_ghost
      show_ghost(new_y)
    end

    def flash_line(lines)
      set_reverse
      set_underline
      set_color(@theme.flash)
      line = DRY_CELL * PLAYFIELD_W
      lines.each { |l| xyprint(PLAYFIELD_X, PLAYFIELD_Y + PLAYFIELD_H - 1 - l, line) }
      reset_colors
    end

    def clear_line(lines)
      set_piece_color(EMPTY)
      line = EMPTY_CELL * PLAYFIELD_W
      lines.each { |l| xyprint(PLAYFIELD_X, PLAYFIELD_Y + PLAYFIELD_H - 1 - l, line) }
      reset_colors
    end

    def show_next
      y = NEXT_Y
      @next_queue.each do |type|
        set_piece_color(type)
        draw_piece(NEXT_X, y, type, NORTH, FILLED_CELL)
        y += 3
      end
      reset_colors
    end

    def clear_next
      y = NEXT_Y
      @next_queue.each do |type|
        draw_piece(NEXT_X, y, type, NORTH, "  ")
        y += 3
      end
    end

    def show_hold
      return if @hold_queue == EMPTY
      if @already_hold
        set_color(@theme.hold)
        draw_piece(HOLD_X, HOLD_Y, @hold_queue, NORTH, INACTIVE_CELL)
      else
        set_piece_color(@hold_queue)
        draw_piece(HOLD_X, HOLD_Y, @hold_queue, NORTH, FILLED_CELL)
      end
      reset_colors
    end

    def clear_hold
      return if @hold_queue == EMPTY
      draw_piece(HOLD_X, HOLD_Y, @hold_queue, NORTH, "  ")
    end

    def draw_scoreboard
      set_bold
      set_color(@theme.score)
      xyprint(SCORE_X, SCORE_Y, "│SCORE:")
      xyprint(SCORE_X, SCORE_Y + 1, "│")
      xyprint(SCORE_X, SCORE_Y + 2, "│")
      xyprint(SCORE_X, SCORE_Y + 3, "│LINES")
      xyprint(SCORE_X, SCORE_Y + 4, "│LEVEL")
      xyprint(SCORE_X, SCORE_Y + 5, "│GOAL")
      reset_colors
    end

    def draw_score
      set_bold
      set_color(@theme.score)
      xyprint(SCORE_X + 1, SCORE_Y + 1, @score.to_s)
      xyprint(SCORE_X + 8, SCORE_Y + 3, @lines_completed.to_s.rjust(4))
      xyprint(SCORE_X + 8, SCORE_Y + 4, @level.to_s.rjust(4))
      xyprint(SCORE_X + 8, SCORE_Y + 5, @goal.to_s.rjust(4))
      reset_colors
    end

    # Shows @last_actions: REN, blank, action, sub action, blank, Back-to-Back.
    def draw_action(flash)
      set_bold
      set_color(@theme.score)
      fields = @last_actions.split(":")
      i = 0
      while i < 6
        text = i < fields.length ? fields[i] : ""
        text = "█" * text.length if flash
        xyprint(SCORE_X, SCORE_Y + 7 + i, " #{text}".ljust(13))
        i += 1
      end
      reset_colors
    end

    def draw_border
      set_bold
      set_color(@theme.border)
      x1 = PLAYFIELD_X - 1
      x2 = PLAYFIELD_X + PLAYFIELD_W * 2
      y1 = PLAYFIELD_Y - 1
      y2 = PLAYFIELD_Y + PLAYFIELD_H

      i = 0
      while i < PLAYFIELD_H
        xyprint(x1, PLAYFIELD_Y + i, "│")
        xyprint(x2, PLAYFIELD_Y + i, "│")
        i += 1
      end
      i = 0
      while i < PLAYFIELD_W
        x = PLAYFIELD_X + i * 2
        xyprint(x, y1, "──")
        xyprint(x, y2, "──")
        i += 1
      end
      xyprint(x1, y1, "┌")
      xyprint(x2, y1, "┐")
      xyprint(x1, y2, "└")
      xyprint(x2, y2, "┘")
      reset_colors
    end

    def draw_help
      set_bold
      set_color(@theme.help)
      y = HELP_Y
      HELP_LINES.each do |line|
        xyprint(HELP_X, y, @help_on ? line : " " * line.length)
        y += 1
      end
      reset_colors
    end

    def draw_pause
      line = "  " * PLAYFIELD_W
      y = 0
      while y < PLAYFIELD_H
        xyprint(PLAYFIELD_X, PLAYFIELD_Y + y, line)
        y += 1
      end
      set_bold
      xyprint(CENTER_X - 3, CENTER_Y, "PAUSE")
      reset_colors
    end

    def flash_perfect_clear
      set_reverse
      draw_perfect_clear
    end

    def draw_perfect_clear
      set_bold
      xyprint(CENTER_X - 3, CENTER_Y, "PERFECT")
      xyprint(CENTER_X - 2, CENTER_Y + 1, "CLEAR")
      reset_colors
    end

    def clear_perfect_clear
      line = EMPTY_CELL * PLAYFIELD_W
      xyprint(PLAYFIELD_X, CENTER_Y, line)
      xyprint(PLAYFIELD_X, CENTER_Y + 1, line)
    end

    def refresh_screen
      clear_screen
      redraw_screen
    end

    def redraw_screen
      draw_help # first: help is the lowest layer
      show_next
      show_hold
      draw_scoreboard
      draw_score
      draw_action(false)
      draw_border
      redraw_playfield
      return if @current_piece == EMPTY
      show_ghost(nil)
      show_current
    end

    def toggle_help
      @help_on = !@help_on
      draw_help
    end

    def toggle_beep
      @beep_on = !@beep_on
      beep
    end

    def toggle_color
      @no_color = !@no_color
      redraw_screen
    end

    def gameover_now
      @gameover = true
      quit
    end

    def quit
      @running = false
      xyprint(CENTER_X - 5, CENTER_Y, "Game Over!")
      flush_screen
    end

    def free_playfield(from)
      y = from
      while y <= BUFFER_ZONE_Y
        x = 0
        while x < PLAYFIELD_W
          @field[y][x] = EMPTY
          x += 1
        end
        y += 1
      end
    end

    # "READY" for a second, then count down from 3.
    def ready
      xyprint(CENTER_X - 3, CENTER_Y, "READY")
      flush_screen
      @host.sleep(1.0)
      i = 3
      while i > 0
        xyprint(CENTER_X - 1, CENTER_Y + 1, i.to_s)
        flush_screen
        @host.sleep(1.0)
        i -= 1
      end
    end
  end
end
