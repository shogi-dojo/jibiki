# frozen_string_literal: true

module Authoring
  # How many example sentences a word cycle asks for. The first 70,000
  # entries get the graded three of a learner entry; past that the words are
  # rare enough that one everyday sentence, in a core entry, is enough
  # (docs/org-format.md §19.1). A cycle remembers how many entries it started
  # with and decides batch by batch, so one that crosses 70,000 switches at the
  # first batch past it, also when it is resumed.
  module ExamplePolicy
    CORE_FROM = 70_000

    module_function

    def count(entries) = entries >= CORE_FROM ? 1 : 3

    # The count for each batch of a cycle that starts with `entries` entries.
    def per_batch(entries, words:, batch_size:)
      (0...words).step(batch_size).map { |offset| count(entries + offset) }
    end

    def entry_count(dir = 'entries') = Dir.glob(File.join(dir, '*', '*.org')).size
  end
end
