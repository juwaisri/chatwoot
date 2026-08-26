require 'fileutils'
require 'json'

$LOAD_PATH.unshift(Rails.root.join('spec').to_s)
require Rails.root.join('spec/rails_helper')

artifact_path = ENV.fetch('MOGADRA_AI_BURST_CONTENT_HTTP_FIXTURE', '')
raise 'burst_content_http_fixture_path_missing' if artifact_path.blank?

artifact_path = File.expand_path(artifact_path)
raise 'burst_content_http_fixture_exists' if File.exist?(artifact_path)

account = FactoryBot.create(:account)
inbox = FactoryBot.create(:inbox, account: account)
reader_agent_bot = FactoryBot.create(:agent_bot, account: account)
writer_agent_bot = FactoryBot.create(:agent_bot, account: account)
contact = FactoryBot.create(:contact, account: account, name: 'Synthetic HTTP Contract Contact')
conversation = FactoryBot.create(
  :conversation,
  account: account,
  inbox: inbox,
  contact: contact,
  status: :open
)
first = FactoryBot.create(
  :message,
  account: account,
  inbox: inbox,
  conversation: conversation,
  sender: contact,
  content: 'synthetic first HTTP fragment'
)
second = FactoryBot.create(
  :message,
  account: account,
  inbox: inbox,
  conversation: conversation,
  sender: contact,
  content: 'مقطع HTTP تجريبي ثان'
)

artifact = {
  artifact_version: 1,
  contract_version: MogadraAi::BurstContentService::CAPABILITY_VERSION,
  scope: {
    account_id: account.id,
    inbox_id: inbox.id,
    conversation_id: conversation.display_id,
    contact_id: contact.id,
    reader_agent_bot_id: reader_agent_bot.id,
    writer_agent_bot_id: writer_agent_bot.id
  },
  requested_message_ids: [second.id, first.id],
  expected_joined_content: "مقطع HTTP تجريبي ثان\nsynthetic first HTTP fragment",
  reader_access_token: reader_agent_bot.access_token.token,
  writer_access_token: writer_agent_bot.access_token.token
}

FileUtils.mkdir_p(File.dirname(artifact_path))
File.open(artifact_path, File::WRONLY | File::CREAT | File::EXCL, 0o600) do |file|
  file.write(JSON.generate(artifact))
end
