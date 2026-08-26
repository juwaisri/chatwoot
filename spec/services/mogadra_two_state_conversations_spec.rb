require 'rails_helper'

RSpec.describe MogadraTwoStateConversations do
  it 'is disabled by default' do
    with_modified_env MOGADRA_TWO_STATE_CONVERSATIONS: nil do
      expect(described_class.enabled?).to be false
    end
  end

  it 'is enabled only when configured' do
    with_modified_env MOGADRA_TWO_STATE_CONVERSATIONS: 'true' do
      expect(described_class.enabled?).to be true
    end
  end
end
