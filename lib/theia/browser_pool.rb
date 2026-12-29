# frozen_string_literal: true

require 'ferrum'

module Theia
  # Lends one browser per capture and reclaims idle browsers at shutdown.
  class BrowserPool
    # An empty slot reserves capacity. Start the browser on its first checkout.
    EMPTY = Object.new.freeze
    @pools = {}
    @lock = Mutex.new

    def self.fetch(key, size:, timeout:, &)
      @lock.synchronize { @pools[key] ||= new(size: size, timeout: timeout, &) }
    end

    def self.shutdown
      pools = @lock.synchronize { @pools.values.tap { @pools.clear } }
      pools.each(&:close)
    end

    def initialize(size:, timeout:, &factory)
      @available = SizedQueue.new(size)
      size.times { @available.push(EMPTY) }
      @timeout = timeout
      @factory = factory
    end

    def with_browser
      slot = @available.pop(timeout: @timeout)
      raise BrowserTimeoutError, 'Timed out waiting for a browser' unless slot

      session = slot.equal?(EMPTY) ? @factory.call : slot
      yield session.browser
    rescue Ferrum::DeadBrowserError
      session&.close
      session = nil
      raise
    ensure
      checkin(session || EMPTY) if slot
    end

    def close
      @available.close
      while (session = @available.pop)
        session.close unless session.equal?(EMPTY)
      end
    end

    private

    def checkin(session)
      @available.push(session)
    rescue ClosedQueueError
      # A capture can finish after shutdown has drained the idle sessions.
      session.close unless session.equal?(EMPTY)
    end
  end
end
