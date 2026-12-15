module Rbtris
  # The Windows console's modes, which stty sets elsewhere. Only the Spinel
  # build on Windows changes anything: it calls the console API through
  # Spinel's FFI. Other Spinel builds compile the stubs below the #else, and
  # MRI never reads the Spinel branch.
  module WindowsConsole
    if RUBY_ENGINE == "spinel"
      # The three functions are declared here rather than by <windows.h>,
      # whose macros would reach the generated code.
      ffi_source <<~C
        #ifdef _WIN32
        typedef void *rbtris_handle;
        __declspec(dllimport) rbtris_handle __stdcall GetStdHandle(unsigned long);
        __declspec(dllimport) int __stdcall GetConsoleMode(rbtris_handle, unsigned long *);
        __declspec(dllimport) int __stdcall SetConsoleMode(rbtris_handle, unsigned long);
        #define RBTRIS_STD_INPUT ((unsigned long)-10)
        #define RBTRIS_STD_OUTPUT ((unsigned long)-11)
        static unsigned long rbtris_input_mode, rbtris_output_mode;
        static int rbtris_saved;
        int rbtris_console_raw(void) {
          rbtris_handle in = GetStdHandle(RBTRIS_STD_INPUT);
          rbtris_handle out = GetStdHandle(RBTRIS_STD_OUTPUT);
          if (!GetConsoleMode(in, &rbtris_input_mode) || !GetConsoleMode(out, &rbtris_output_mode)) return 0;
          rbtris_saved = 1;
          /* Input: off ENABLE_PROCESSED_INPUT (Ctrl-C arrives as a byte),
             ENABLE_LINE_INPUT and ENABLE_ECHO_INPUT; on
             ENABLE_VIRTUAL_TERMINAL_INPUT, so arrows and F1 arrive as the
             escape sequences a terminal sends. */
          SetConsoleMode(in, (rbtris_input_mode & ~0x0007ul) | 0x0200ul);
          /* Output: ENABLE_PROCESSED_OUTPUT and
             ENABLE_VIRTUAL_TERMINAL_PROCESSING, for the escape sequences. */
          SetConsoleMode(out, rbtris_output_mode | 0x0005ul);
          return 1;
        }
        void rbtris_console_restore(void) {
          if (!rbtris_saved) return;
          SetConsoleMode(GetStdHandle(RBTRIS_STD_INPUT), rbtris_input_mode);
          SetConsoleMode(GetStdHandle(RBTRIS_STD_OUTPUT), rbtris_output_mode);
          rbtris_saved = 0;
        }
        #else
        int rbtris_console_raw(void) { return 0; }
        void rbtris_console_restore(void) {}
        #endif
      C
      ffi_func :rbtris_console_raw, [], :bool
      ffi_func :rbtris_console_restore, [], :void
    else
      def self.rbtris_console_raw
        false
      end

      def self.rbtris_console_restore
        nil
      end
    end

    # Puts the console in raw mode with escape sequences on, and returns
    # true; returns false where there is no Windows console to set.
    def self.raw
      WindowsConsole.rbtris_console_raw
    end

    # Puts back the modes `raw` changed, if it changed any.
    def self.restore
      WindowsConsole.rbtris_console_restore
    end
  end
end
