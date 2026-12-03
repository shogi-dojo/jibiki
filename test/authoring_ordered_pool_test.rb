# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../lib/authoring/ordered_pool'

class AuthoringOrderedPoolTest < Minitest::Test
  def test_results_come_back_in_item_order_even_when_later_items_finish_first
    seen = Authoring::OrderedPool.each([3, 1, 2, 0], size: 4, work: lambda { |n|
      sleep(n * 0.02)
      n * 10
    }).to_a

    assert_equal [[3, 30], [1, 10], [2, 20], [0, 0]], seen
  end

  def test_runs_at_most_size_items_at_once_on_size_threads
    running = 0
    peak = 0
    lock = Mutex.new
    before = Thread.list.size
    threads = 0
    work = lambda do |_|
      lock.synchronize do
        running += 1
        peak = [peak, running].max
        threads = [threads, Thread.list.size - before].max
      end
      sleep 0.01
      lock.synchronize { running -= 1 }
    end
    Authoring::OrderedPool.each((1..40).to_a, size: 3, work:) { nil }

    assert_equal 3, peak
    assert_operator threads, :<=, 3
  end

  def test_an_error_is_raised_at_its_items_turn_after_earlier_items
    yielded = []
    error = assert_raises(RuntimeError) do
      Authoring::OrderedPool.each([1, 2, 3], size: 2, work: lambda { |n|
        raise "bad #{n}" if n == 2

        n
      }) { |item, _| yielded << item }
    end

    assert_equal 'bad 2', error.message
    assert_equal [1], yielded
  end

  def test_leaving_early_starts_no_more_items
    started = Queue.new
    Authoring::OrderedPool.each((1..20).to_a, size: 2, work: lambda { |n|
      started << n
      sleep 0.01
    }) { |item, _| break if item == 1 }
    sleep 0.05

    assert_operator started.size, :<=, 4
  end

  def test_no_items
    assert_empty Authoring::OrderedPool.each([], size: 4, work: ->(_) { raise 'unused' }).to_a
  end
end
