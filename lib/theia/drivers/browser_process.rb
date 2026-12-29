# frozen_string_literal: true

require 'socket'
require 'timeout'

module Theia
  module Drivers
    # Starts and owns an external CDP server process.
    class BrowserProcess
      def self.executable(name)
        ENV.fetch('PATH', '').split(File::PATH_SEPARATOR).filter_map do |directory|
          path = File.join(directory, name)
          path if File.file?(path) && File.executable?(path)
        end.first
      end

      def initialize(engine, executable, timeout)
        @engine = engine
        @executable = executable
        @timeout = timeout
      end

      def start
        # Ask the OS for an ephemeral loopback port, then release it for the
        # child. Connect only after the child has started listening.
        port = TCPServer.open('127.0.0.1', 0) { |socket| socket.local_address.ip_port }
        argv = [@executable, 'serve', '--port', port.to_s, '--host', '127.0.0.1']
        @pid = Process.spawn(*argv, in: File::NULL, out: File::NULL, err: File::NULL)
        wait_for_port(port)
        "ws://127.0.0.1:#{port}"
      rescue SystemCallError => e
        stop
        raise BrowserError, e.message
      rescue BrowserError
        stop
        raise
      end

      def stop
        return unless @pid

        # Give the server a grace period to exit, then reap it even if it needs SIGKILL.
        Process.kill('TERM', @pid)
        Timeout.timeout(2) { Process.wait(@pid) }
      rescue Timeout::Error
        Process.kill('KILL', @pid)
        Process.wait(@pid)
      rescue Errno::ESRCH, Errno::ECHILD
        nil
      ensure
        @pid = nil
      end

      private

      def wait_for_port(port)
        # Use a monotonic clock so a wall-clock adjustment cannot change the timeout.
        deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + @timeout
        loop do
          if Process.waitpid(@pid, Process::WNOHANG)
            @pid = nil
            raise BrowserError, "#{@engine} exited before opening its CDP port"
          end
          begin
            return Socket.tcp('127.0.0.1', port, connect_timeout: 0.1) { true }
          rescue Errno::ECONNREFUSED, Errno::ETIMEDOUT
            if Process.clock_gettime(Process::CLOCK_MONOTONIC) >= deadline
              raise BrowserTimeoutError,
                    "#{@engine} did not open its CDP port"
            end

            sleep(0.02)
          end
        end
      end
    end
  end
end
