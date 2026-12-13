# Tests that run the same way under MRI (`ruby test/test_rbtris.rb`) and as a
# Spinel binary (`spinel test/test_rbtris.rb -o build/test_rbtris`). No test
# framework, so that both can run it.

require_relative "../lib/rbtris"

# A host with a fake clock: sleeping only moves the clock.
class FakeHost
  attr_reader :output

  def initialize
    @t = 0.0
    @output = +""
  end

  def now
    @t
  end

  def sleep(seconds)
    @t += seconds
  end

  def advance(seconds)
    @t += seconds
  end

  def write(str)
    @output << str
  end

  def discard_input; end

  def log(_msg); end
end

class TestRun
  attr_reader :failures, :count

  def initialize
    @failures = 0
    @count = 0
  end

  def check(name, expected, actual)
    @count += 1
    if expected == actual
      puts "ok #{@count} - #{name}"
    else
      @failures += 1
      puts "not ok #{@count} - #{name}: expected #{expected.inspect}, got #{actual.inspect}"
    end
  end
end

def new_game(seed)
  options = Rbtris::Options.new
  options.seed = seed
  game = Rbtris::Game.new(options, FakeHost.new)
  game.setup
  game
end

def fill_row(game, y, except)
  x = 0
  while x < Rbtris::PLAYFIELD_W
    game.set_cell(x, y, except.include?(x) ? Rbtris::EMPTY : Rbtris::Z_PIECE)
    x += 1
  end
end

def field_empty?(game)
  y = 0
  while y <= Rbtris::BUFFER_ZONE_Y
    x = 0
    while x < Rbtris::PLAYFIELD_W
      return false if game.cell(x, y) != Rbtris::EMPTY
      x += 1
    end
    y += 1
  end
  true
end

def deal(seed, count)
  rng = Rbtris::Rng.new(seed)
  out = []
  out.concat(rng.shuffle([1, 2, 3, 4, 5, 6, 7])) while out.length < count
  out[0, count]
end

def keys(input, str, capture)
  out = []
  str.each_char do |ch|
    cmd = input.feed(ch, capture)
    out << cmd if cmd != Rbtris::NO_COMMAND
  end
  out
end

t = TestRun.new

# Piece order: the expected values come from shtris's own shuffle.
t.check("seed 1 deals as shtris", [2, 4, 6, 5, 3, 7, 1, 1, 2, 7, 3, 4, 6, 5, 7, 3, 2, 5, 1, 4, 6], deal(1, 21))
t.check("seed 12345 deals as shtris", [4, 1, 7, 5, 3, 6, 2, 2, 5, 1, 3, 4, 7, 6, 7, 4, 6, 1, 2, 3, 5], deal(12345, 21))
t.check("seed 4294967295 deals as shtris", [3, 2, 6, 4, 1, 5, 7, 3, 2, 5, 4, 1, 6, 7, 3, 1, 2, 5, 7, 4, 6], deal(4294967295, 21))

game = new_game(1)
t.check("next queue holds 7 pieces", [2, 4, 6, 5, 3, 7, 1], game.next_queue)
t.check("level starts at 1", 1, game.level)
t.check("goal of level 1", 5, game.goal)

# Keys
input = Rbtris::Input.new
t.check("arrow keys", [Rbtris::ROTATE_CW, Rbtris::SOFT_DROP, Rbtris::RIGHT, Rbtris::LEFT], keys(input, "\e[A\e[B\e[C\e[D", true))
t.check("letter keys", [Rbtris::ROTATE_CW, Rbtris::ROTATE_CCW, Rbtris::HOLD, Rbtris::HARD_DROP, Rbtris::PAUSE], keys(input, "xzc \t", true))
t.check("modified arrows are ignored", [], keys(input, "\e[1;5A\e[1;2D", true))
t.check("F1 pauses", [Rbtris::PAUSE], keys(input, "\eOP", true))
t.check("upper case toggles", [Rbtris::REFRESH_SCREEN, Rbtris::TOGGLE_COLOR, Rbtris::TOGGLE_BEEP, Rbtris::TOGGLE_HELP], keys(input, "RCBH", true))
t.check("released input drops keys", [], keys(input, "xz", false))
t.check("Ctrl-C aborts even when released", [Rbtris::ABORT], keys(input, "\x03", false))
t.check("ESC ESC quits, then the reader stops", [Rbtris::QUIT], keys(input, "\e\exz", true))

# A quad that leaves nothing: quad + perfect clear + hard drop.
game = new_game(1)
y = 0
while y < 4
  fill_row(game, y, [0])
  y += 1
end
game.place_piece(Rbtris::I_PIECE, -2, 10, Rbtris::EAST)
game.command(Rbtris::HARD_DROP)
t.check("quad score", 800 + 2000 + 2 * 7, game.score)
t.check("quad lines", 8, game.lines_completed)
t.check("quad levels up", 2, game.level)
t.check("perfect clear", true, game.perfect_clear)
t.check("field is empty", true, field_empty?(game))
t.check("quad label", "::Quad:", game.last_actions)
t.check("next piece spawned", Rbtris::I_PIECE, game.current_piece)

# T-Spin Double into a T slot with an overhang at (3, 2).
game = new_game(1)
fill_row(game, 0, [4])
fill_row(game, 1, [3, 4, 5])
game.set_cell(3, 2, Rbtris::Z_PIECE)
game.place_piece(Rbtris::T_PIECE, 3, 2, Rbtris::EAST)
game.command(Rbtris::ROTATE_CW)
t.check("T rotated south", Rbtris::SOUTH, game.current_rotation)
game.command(Rbtris::HARD_DROP)
t.check("T-Spin Double score", 1200, game.score)
t.check("T-Spin Double label", "::T-Spin: Double", game.last_actions)
t.check("T-Spin Double lines", 12, game.lines_completed)
t.check("overhang fell to the floor", Rbtris::Z_PIECE, game.cell(3, 0))
t.check("not a perfect clear", false, game.perfect_clear)
t.check("Back-to-Back sequence started", true, game.b2b_sequence_continues)

# Back-to-Back and combo
game = new_game(1)
game.update_score_on_completion(Rbtris::ACTION_QUAD)
t.check("first quad", 800, game.score)
game.update_score_on_completion(Rbtris::ACTION_QUAD)
t.check("Back-to-Back quad with 1 REN at level 2", 800 + 1600 + 800 + 100, game.score)
t.check("Back-to-Back label", "1 REN::Quad:::Back-to-Back", game.last_actions)
game.update_score_on_completion(Rbtris::ACTION_SINGLE)
t.check("single breaks Back-to-Back", false, game.b2b_sequence_continues)
t.check("combo counter", 2, game.combo_counter)
game.update_score_on_completion(Rbtris::ACTION_NONE)
t.check("no clear ends the combo", -1, game.combo_counter)
t.check("REN line cleared", "::Single:", game.last_actions)

# Super Rotation System: an I piece against the left wall kicks right.
game = new_game(1)
game.place_piece(Rbtris::I_PIECE, -1, 10, Rbtris::WEST)
game.command(Rbtris::ROTATE_CW)
t.check("I kicked off the wall", [Rbtris::NORTH, 0, 10], [game.current_rotation, game.current_x, game.current_y])

# Classic rotation does not kick.
options = Rbtris::Options.new
options.seed = 1
options.classic_rotation = true
game = Rbtris::Game.new(options, FakeHost.new)
game.setup
game.place_piece(Rbtris::I_PIECE, -1, 10, Rbtris::WEST)
game.command(Rbtris::ROTATE_CW)
t.check("classic rotation refuses", Rbtris::WEST, game.current_rotation)

# Extended Placement: the 15th move on the floor locks the piece down.
game = new_game(1)
game.place_piece(Rbtris::O_PIECE, 3, 1, Rbtris::NORTH)
game.command(Rbtris::LEFT)
t.check("lock phase starts on landing", true, game.lock_phase)
i = 1
while i < Rbtris::LOCKDOWN_ALLOWED_MANIPULATIONS
  game.command(i.odd? ? Rbtris::RIGHT : Rbtris::LEFT)
  i += 1
end
t.check("locked after 15 moves", [Rbtris::O_PIECE, Rbtris::O_PIECE], [game.cell(3, 0), game.cell(4, 0)])
t.check("next piece after lock", Rbtris::I_PIECE, game.current_piece)

# Timers: a piece falls once per FALL_SPEED and locks 0.5 s after landing.
host = FakeHost.new
options = Rbtris::Options.new
options.seed = 1
game = Rbtris::Game.new(options, host)
game.start
t.check("first piece is I", Rbtris::I_PIECE, game.current_piece)
t.check("piece at spawn", Rbtris::START_Y, game.current_y)
host.advance(1.0)
game.run_timers(host.now)
t.check("fell one row after 1 s", Rbtris::START_Y - 1, game.current_y)
game.command(Rbtris::SOFT_DROP)
t.check("soft drop scores 1", 1, game.score)
steps = 0
while game.current_y > 1 && steps < 30
  game.command(Rbtris::SOFT_DROP)
  steps += 1
end
t.check("on the floor", 1, game.current_y)
host.advance(0.6)
game.run_timers(host.now)
t.check("locked by the timer", Rbtris::I_PIECE, game.cell(3, 0))
t.check("next piece is L", Rbtris::L_PIECE, game.current_piece)

# Block out: a new piece that does not fit ends the game.
game = new_game(1)
y = 0
while y <= Rbtris::BUFFER_ZONE_Y
  fill_row(game, y, [0])
  y += 1
end
game.get_next
t.check("block out is game over", [true, false], [game.gameover, game.running])

puts "#{t.count} tests, #{t.failures} failures"
exit(t.failures == 0 ? 0 : 1)
