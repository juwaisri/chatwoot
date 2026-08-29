module AccessTokenAuthHelper
  BOT_ACCESSIBLE_ENDPOINTS = {
    'api/v1/accounts/conversations' => %w[show toggle_status toggle_typing_status toggle_priority create update custom_attributes],
    'api/v1/accounts/conversations/messages' => ['create'],
    'api/v1/accounts/conversations/assignments' => ['create'],
    'api/v1/accounts/conversations/labels' => %w[index create]
  }.freeze

  def ensure_access_token
    token = request.headers[:api_access_token] || request.headers[:HTTP_API_ACCESS_TOKEN]
    @access_token = AccessToken.find_by(token: token) if token.present?
  end

  def authenticate_access_token!
    ensure_access_token
    render_unauthorized('Invalid Access Token') && return if @access_token.blank?

    # NOTE: This ensures that current_user is set and available for the rest of the controller actions
    @resource = @access_token.owner
    Current.user = @resource if allowed_current_user_type?(@resource)
  end

  def allowed_current_user_type?(resource)
    return true if resource.is_a?(User)
    return true if resource.is_a?(AgentBot)

    false
  end

  def validate_bot_access_token!
    return if @resource.is_a?(AgentBot) && agent_bot_accessible?
    return if @resource.is_a?(User) && !mogadra_ai_reader_endpoint?

    render_unauthorized('Access to this endpoint is not authorized for bots')
  end

  def agent_bot_accessible?
    if mogadra_ai_reader_endpoint?
      return MogadraAi::BurstContentConfiguration.route_accessible?(
        actor: @resource,
        account_id: params[:account_id],
        conversation_display_id: params[:conversation_id].presence || params[:id]
      )
    end
    return false if MogadraAi::BurstContentConfiguration.reader_agent_bot?(@resource)

    BOT_ACCESSIBLE_ENDPOINTS.fetch(params[:controller], []).include?(params[:action])
  end

  def mogadra_ai_reader_endpoint?
    %w[
      api/v1/accounts/conversations/mogadra_ai_burst_contents
      api/v1/accounts/conversations/mogadra_ai_owner_shadow_identity
      api/v1/accounts/conversations/mogadra_ai_owner_shadow_media
    ].include?(params[:controller]) && params[:action] == 'show'
  end
end
