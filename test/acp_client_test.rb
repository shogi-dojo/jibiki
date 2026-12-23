# frozen_string_literal: true

require 'json'
require 'minitest/autorun'
require 'fileutils'
require 'rbconfig'
require 'tmpdir'
require_relative '../lib/acp_client'

class AcpClientTest < Minitest::Test
  FAKE = [RbConfig.ruby, File.expand_path('fixtures/fake_acp_agent.rb', __dir__)].freeze

  def client(provider: 'codex', mode: 'none', **opts)
    env = { 'FAKE_PROMPT_MODE' => mode }.merge(opts.delete(:env) || {})
    AcpClient.new(provider:, command: FAKE, env:, timeout: 20, **opts)
  end

  def report(result) = JSON.parse(result.text)

  def test_override_mode_sends_rules_as_system_prompt
    result = client(provider: 'claude', mode: 'override', model: 'big').prompt(system: 'RULES', user: 'WORDS')
    seen = report(result)

    assert_equal({ 'mode' => 'override', 'content' => [{ 'type' => 'text', 'text' => 'RULES' }] }, seen['system_prompt'])
    assert_equal 'WORDS', seen['prompt']
    assert_equal({ 'claudeCode' => { 'options' => { 'tools' => [], 'settingSources' => [] } } }, seen['meta'])
    assert_equal 'big (option)', seen['model']
    assert_equal 'big', result.model
  end

  def test_reply_usage_and_refused_permission
    result = client.prompt(system: nil, user: 'hi')

    assert_equal 'end_turn', result.stop_reason
    assert_equal({ 'inputTokens' => 100, 'outputTokens' => 20 }, result.usage)
    assert_equal({ 'used' => 120, 'size' => 1000 }, result.usage_update)
    assert_equal 1, result.tool_calls
    assert_equal({ 'outcome' => { 'outcome' => 'selected', 'optionId' => 'no' } }, report(result)['permission'])
  end

  def test_append_only_adapter_and_effort_suffixed_model
    seen = report(client(mode: 'append', model: 'big[high]', effort: 'low').prompt(system: 'RULES', user: 'WORDS'))

    assert_equal 'append', seen.dig('system_prompt', 'mode')
    assert_equal 'big[high] (set_model)', seen['model']
    assert_equal 'low (option)', seen['effort']
  end

  def test_rules_are_prepended_without_system_prompt_support
    seen = report(client.prompt(system: 'RULES', user: 'WORDS'))

    assert_nil seen['system_prompt']
    assert_equal "RULES\n\nWORDS", seen['prompt']
  end

  def test_clients_of_one_account_sign_in_one_at_a_time
    Dir.mktmpdir do |dir|
      log = File.join(dir, 'auth')
      Array.new(3) { Thread.new { client(provider: 'gemini', env: { 'FAKE_AUTH_LOG' => log }).prompt(system: nil, user: 'x') } }
           .each(&:join)

      assert_equal '<><><>', File.read(log)
    end
  end

  def test_host_session_env_is_scrubbed_and_home_is_set
    ENV['CLAUDE_TEST_LEAK'] = '1'
    seen = report(client(home: '/tmp/codex-acct').prompt(system: nil, user: 'x'))

    assert_empty seen['host_env']
    assert_equal '/tmp/codex-acct', seen['account']
  ensure
    ENV.delete('CLAUDE_TEST_LEAK')
  end

  def test_author_credentials_reach_the_adapter_without_their_prefix
    ENV['CLAUDE_CODE_OAUTH_TOKEN'] = 'host'
    ENV['AUTHOR_CLAUDE_CODE_OAUTH_TOKEN'] = 'author'
    seen = report(client(provider: 'claude').prompt(system: nil, user: 'x'))

    assert_equal({ 'CLAUDE_CODE_OAUTH_TOKEN' => 'author' }, seen['host_env'])
  ensure
    ENV.delete('CLAUDE_CODE_OAUTH_TOKEN')
    ENV.delete('AUTHOR_CLAUDE_CODE_OAUTH_TOKEN')
  end

  def test_antigravity_account_gets_its_own_gemini_home_and_file_token
    seen = report(client(provider: 'antigravity', home: '/tmp/agy-acct').prompt(system: nil, user: 'x'))

    assert_equal '/tmp/agy-acct', seen['gemini_home']
    assert_equal '1', seen['file_storage']
  end

  def test_antigravity_default_account_keeps_gemini_and_keychain
    seen = report(client(provider: 'antigravity').prompt(system: nil, user: 'x'))

    assert_nil seen['gemini_home']
    assert_nil seen['file_storage']
  end

  def test_other_providers_do_not_get_the_antigravity_token_switch
    seen = report(client(home: '/tmp/codex-acct').prompt(system: nil, user: 'x'))

    assert_nil seen['file_storage']
  end

  def test_antigravity_account_names_map_to_homes
    assert_nil AcpClient.account_home('antigravity', 'main')
    assert_equal '~/.gemini-acp-2', AcpClient.account_home('antigravity', '2')
    assert_raises(AcpClient::Error) { AcpClient.account_home('antigravity', '../x') }
    assert_raises(AcpClient::Error) { AcpClient.account_home('codex', '2') }
  end

  def test_antigravity_accounts_lists_main_and_named_homes_with_sign_in
    Dir.mktmpdir do |home|
      FileUtils.mkdir_p(File.join(home, '.gemini-acp-2/antigravity-acp'))
      File.write(File.join(home, '.gemini-acp-2/antigravity-acp/acp_token.json'), '{}')
      FileUtils.mkdir_p(File.join(home, '.gemini-acp-work'))
      with_home(home) do
        assert_equal [['main', "#{home}/.gemini", nil], ['2', "#{home}/.gemini-acp-2", true],
                      ['work', "#{home}/.gemini-acp-work", false]], AcpClient.antigravity_accounts
      end
    end
  end

  def with_home(home)
    old = ENV.fetch('HOME', nil)
    ENV['HOME'] = home
    yield
  ensure
    ENV['HOME'] = old
  end

  def test_shutdown_releases_the_stderr_reader_when_a_grandchild_holds_stderr
    # Other tests leave threads behind (Timeout's, a reaper), so count ours only.
    3.times { client(env: { 'FAKE_STDERR_HOLDER' => '1' }).prompt(system: nil, user: 'hi') }

    assert_empty(Thread.list.select { |thread| thread.name == AcpClient::STDERR_READER })
  end

  # The 2000-word cycle once died here: Timeout.timeout needs a thread, and
  # the process could not allocate one.
  def test_shutdown_terminates_a_lingering_agent_without_new_threads
    acp = client(env: { 'FAKE_LINGER' => '1' })
    acp.send(:spawn_agent, Dir.tmpdir, nil)
    wait = acp.instance_variable_get(:@wait)
    without_new_threads { acp.send(:shutdown) }

    refute_predicate wait, :alive?
  end

  def without_new_threads
    no_thread = proc { |*| raise ThreadError, "can't alloc thread" }
    saved = [[Thread, :new], [Timeout, :timeout]].map { |mod, name| [mod, name, mod.method(name)] }
    saved.each { |mod, name, _| mod.define_singleton_method(name, &no_thread) }
    yield
  ensure
    saved.each { |mod, name, original| mod.define_singleton_method(name, original) }
  end

  def test_agent_exit_raises
    err = assert_raises(AcpClient::Error) do
      client(env: { 'FAKE_EXIT_ON_PROMPT' => '1' }).prompt(system: nil, user: 'x')
    end
    assert_match(/agent exited/, err.message)
  end

  def test_describe_returns_session_info
    info = client.describe

    assert_equal 'base', info.dig('models', 'currentModelId')
  end
end
