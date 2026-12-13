module Rbtris
  # xorshift32 and the "rotate, then pick the head" shuffle of shtris, so that
  # `--seed N` deals the same pieces as `shtris --seed N`.
  class Rng
    MASK32 = 4294967295

    attr_reader :state

    def initialize(seed)
      @state = seed
    end

    def next_value
      v = @state
      v ^= (v << 13) & MASK32
      v ^= (v >> 17) & 131071
      v ^= (v << 5) & MASK32
      @state = v
      v
    end

    # Fisher-Yates as shtris writes it: rotate the list left by a random
    # amount, then take its head.
    def shuffle(items)
      rest = items.dup
      shuffled = []
      while rest.length > 1
        shift = next_value % rest.length
        shuffled << rest[shift]
        rest = rest[(shift + 1)..-1] + rest[0, shift]
      end
      shuffled << rest[0]
      shuffled
    end

    # A seed in 1..4294967295 from /dev/urandom, or the clock without it.
    def self.random_seed
      seed = 0
      begin
        File.open("/dev/urandom", "rb") do |f|
          bytes = f.read(4)
          seed = bytes.unpack1("L") if bytes && bytes.bytesize == 4
        end
      rescue StandardError
        seed = 0
      end
      seed = Time.now.to_i & MASK32 if seed == 0
      seed = 1 if seed == 0
      seed
    end
  end
end
