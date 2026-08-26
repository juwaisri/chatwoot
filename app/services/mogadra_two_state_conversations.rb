class MogadraTwoStateConversations
  def self.enabled?
    ActiveModel::Type::Boolean.new.cast(ENV.fetch('MOGADRA_TWO_STATE_CONVERSATIONS', false))
  end
end
