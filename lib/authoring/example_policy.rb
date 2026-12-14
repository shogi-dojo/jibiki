# frozen_string_literal: true

module Authoring
  # How many example sentences a word cycle asks for. The first 70,000
  # entries get the graded three of a learner entry; past that the words are
  # rare enough that one everyday sentence, in a core entry, is enough
  # (docs/org-format.md §19.1). A cycle decides once, from the entries it
  # starts with, and keeps that count when it is resumed.
  module ExamplePolicy
    CORE_FROM = 70_000

    module_function

    def count(entries) = entries >= CORE_FROM ? 1 : 3

    def entry_count(dir = 'entries') = Dir.glob(File.join(dir, '*', '*.org')).size
  end
end
