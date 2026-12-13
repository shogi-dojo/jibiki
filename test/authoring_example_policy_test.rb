# frozen_string_literal: true

require 'minitest/autorun'
require 'tmpdir'
require 'fileutils'
require_relative '../lib/authoring/example_policy'

class AuthoringExamplePolicyTest < Minitest::Test
  def test_three_examples_below_seventy_thousand_entries
    assert_equal 3, Authoring::ExamplePolicy.count(0)
    assert_equal 3, Authoring::ExamplePolicy.count(69_999)
  end

  def test_one_example_from_seventy_thousand_entries
    assert_equal 1, Authoring::ExamplePolicy.count(70_000)
    assert_equal 1, Authoring::ExamplePolicy.count(80_000)
  end

  def test_entry_count_counts_org_files_in_entry_buckets
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(File.join(dir, '1381'))
      FileUtils.mkdir_p(File.join(dir, '1472'))
      File.write(File.join(dir, '1381', '1381380-ao.org'), '')
      File.write(File.join(dir, '1472', '1472960-tomogara.org'), '')
      File.write(File.join(dir, '1472', 'notes.txt'), '')

      assert_equal 2, Authoring::ExamplePolicy.entry_count(dir)
    end
  end
end
