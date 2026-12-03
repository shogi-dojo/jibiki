#!/usr/bin/env ruby
# frozen_string_literal: true

# Lists the models and config options an ACP adapter offers, without sending
# a prompt (no usage is spent):
#
#   ruby scripts/acp_models.rb claude codex gemini
#   ruby scripts/acp_models.rb --home ~/.codex-multi-2 codex
#   ruby scripts/acp_models.rb --account 2 antigravity   # also signs it in
#   ruby scripts/acp_models.rb --accounts                # Antigravity accounts

require 'optparse'
require_relative '../lib/acp_client'

options = {}
OptionParser.new do |cli|
  cli.banner = 'Usage: acp_models.rb [--home DIR | --account NAME] [--log] PROVIDER... | --accounts'
  cli.on('--home DIR', 'Account config dir (CLAUDE_CONFIG_DIR / CODEX_HOME / GEMINI_HOME)') { |v| options[:home] = v }
  cli.on('--account NAME', 'Antigravity account: main or NAME for ~/.gemini-acp-NAME') { |v| options[:account] = v }
  cli.on('--accounts', 'List Antigravity accounts and exit') { options[:list] = true }
  cli.on('--log', 'Print the JSON-RPC traffic to stderr') { options[:log] = $stderr }
end.parse!
if options[:list]
  AcpClient.antigravity_accounts.each do |name, home, signed_in|
    state = { true => 'signed in', false => 'not signed in', nil => 'Keychain' }.fetch(signed_in)
    puts format('%-10s %-40s %s', name, home, state)
  end
  exit
end
providers = ARGV.empty? ? AcpClient::PROFILES.keys : ARGV
options[:home] = AcpClient.account_home('antigravity', options[:account]) if options[:account]

providers.each do |provider|
  info = AcpClient.new(provider:, home: options[:home], log: options[:log], timeout: 120).describe
  puts "== #{provider}"
  models = info['models']
  if models
    puts "models (current #{models['currentModelId']}):"
    Array(models['availableModels']).each { |m| puts "  #{m['modelId']}  #{m['name']}" }
  end
  Array(info['configOptions']).each do |opt|
    values = Array(opt['options']).map { |o| o['value'] || o['id'] }
    puts "option #{opt['id']} [#{opt['category']}] = #{opt['currentValue']}  (#{values.join(', ')})"
  end
rescue AcpClient::Error => e
  puts "== #{provider}: #{e.message}"
end
