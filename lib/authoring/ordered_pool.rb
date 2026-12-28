# frozen_string_literal: true

module Authoring
  # Runs work on a fixed number of threads and hands the results back in
  # the order of the items, each as soon as it and every item before it are
  # done. A long cycle keeps `size` threads, not one per batch.
  module OrderedPool
    module_function

    # Yields item, result for each item in order. An error raised by the
    # work is raised here when its item's turn comes. Leaving early (break,
    # abort, an error) stops the workers from starting more items.
    def each(items, size:, work:)
      return enum_for(:each, items, size:, work:) unless block_given?

      jobs = Thread::Queue.new
      items.each_with_index { |item, index| jobs << [item, index] }
      jobs.close
      results = Array.new(items.size) { Thread::Queue.new }
      workers = Array.new(size.clamp(1, [items.size, 1].max)) do
        Thread.new do
          while (job = jobs.pop)
            item, index = job
            results[index] << begin
              [:ok, work.call(item)]
            rescue Exception => e # rubocop:disable Lint/RescueException -- re-raised in the caller
              [:error, e]
            end
          end
        end
      end

      items.each_with_index do |item, index|
        kind, value = results[index].pop
        raise value if kind == :error

        yield item, value
      end
      workers.each(&:join)
      nil
    ensure
      jobs&.clear
    end
  end
end
