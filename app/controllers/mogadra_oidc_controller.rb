class MogadraOidcController < ActionController::Base # rubocop:disable Rails/ApplicationController
  protect_from_forgery with: :exception
  skip_before_action :verify_authenticity_token, only: :backchannel_logout

  FLOW_TTL = 5.minutes

  def start
    return redirect_to_login('mogadra-sso-disabled') unless configuration.ready?

    state = SecureRandom.urlsafe_base64(32)
    nonce = SecureRandom.urlsafe_base64(32)
    verifier = SecureRandom.urlsafe_base64(64)
    session[:mogadra_oidc_flow] = {
      'state' => state,
      'nonce' => nonce,
      'verifier' => verifier,
      'return_to' => configuration.valid_return_path(params[:return_to]),
      'started_at' => Time.current.to_i
    }

    challenge = Base64.urlsafe_encode64(Digest::SHA256.digest(verifier), padding: false)
    redirect_to oidc_client.authorization_url(state: state, nonce: nonce, code_challenge: challenge), allow_other_host: true
  rescue MogadraOidc::Configuration::Error => e
    log_failure(e)
    redirect_to_login('mogadra-sso-unavailable')
  end

  def callback
    flow = session.delete(:mogadra_oidc_flow)
    validate_callback!(flow)

    tokens = oidc_client.exchange_code(code: params.require(:code), code_verifier: flow.fetch('verifier'))
    claims = token_verifier.verify_login!(tokens.fetch('id_token'), expected_nonce: flow.fetch('nonce'))
    user = identity_resolver.resolve!(claims)
    session_registry.record!(claims: claims, user: user)
    establish_chatwoot_handoff(user)

    Rails.logger.info("Mogadra OIDC login succeeded user_id=#{user.id}")
    redirect_to chatwoot_login_url(flow.fetch('return_to')), allow_other_host: true
  rescue ActionController::ParameterMissing, KeyError, CallbackError,
         MogadraOidc::Client::Error, MogadraOidc::TokenVerifier::Error,
         MogadraOidc::IdentityResolver::Error, MogadraOidc::SessionRegistry::Error,
         MogadraOidc::Configuration::Error => e
    log_failure(e)
    redirect_to_login('mogadra-sso-failed')
  end

  def logout
    return redirect_to_login('mogadra-sso-disabled') unless configuration.ready?

    query = {
      client_id: configuration.client_id,
      post_logout_redirect_uri: "#{configuration.frontend_url}/app/login"
    }
    redirect_to "#{configuration.end_session_endpoint}?#{query.to_query}", allow_other_host: true
  rescue MogadraOidc::Configuration::Error => e
    log_failure(e)
    redirect_to_login('mogadra-sso-unavailable')
  end

  def backchannel_logout
    return head :not_found unless configuration.ready?

    claims = token_verifier.verify_backchannel_logout!(params.require(:logout_token))
    user = session_registry.resolve_user(claims)
    revoke_user_sessions!(user) if user
    head :no_content
  rescue ActionController::ParameterMissing, KeyError, MogadraOidc::TokenVerifier::Error,
         MogadraOidc::Configuration::Error => e
    log_failure(e)
    head :bad_request
  end

  private

  class CallbackError < StandardError; end

  def configuration
    @configuration ||= MogadraOidc::Configuration.new
  end

  def oidc_client
    @oidc_client ||= MogadraOidc::Client.new(configuration: configuration)
  end

  def token_verifier
    @token_verifier ||= MogadraOidc::TokenVerifier.new(configuration: configuration)
  end

  def identity_resolver
    @identity_resolver ||= MogadraOidc::IdentityResolver.new
  end

  def session_registry
    @session_registry ||= MogadraOidc::SessionRegistry.new
  end

  def validate_callback!(flow)
    raise CallbackError, 'OIDC flow state is missing' unless flow.is_a?(Hash)
    raise CallbackError, 'OIDC provider returned an error' if params[:error].present?
    raise CallbackError, 'OIDC flow expired' if flow.fetch('started_at').to_i < FLOW_TTL.ago.to_i
    raise CallbackError, 'OIDC state mismatch' unless secure_equal?(flow.fetch('state'), params[:state])
  rescue KeyError
    raise CallbackError, 'OIDC flow state is incomplete'
  end

  def chatwoot_login_url(return_to)
    query = {
      mogadra_oidc: 'complete',
      return_to: configuration.valid_return_path(return_to)
    }
    "#{configuration.frontend_url}/app/login?#{query.to_query}"
  end

  def establish_chatwoot_handoff(user)
    session[:mogadra_oidc_handoff] = {
      'user_id' => user.id,
      'sso_auth_token' => user.generate_sso_auth_token
    }
  end

  def redirect_to_login(error)
    query = { error: error }.to_query
    redirect_to "#{configuration.frontend_url}/app/login?#{query}", allow_other_host: true
  rescue MogadraOidc::Configuration::Error
    redirect_to "/app/login?#{query}"
  end

  def revoke_user_sessions!(user)
    user.with_lock do
      user.tokens = {}
      user.save!
      user.user_sessions.delete_all
      user.mogadra_oidc_sessions.delete_all
    end
    Rails.logger.info("Mogadra OIDC back-channel logout revoked sessions user_id=#{user.id}")
  end

  def secure_equal?(left, right)
    left_value = left.to_s
    right_value = right.to_s
    return false if left_value.blank? || right_value.blank?

    ActiveSupport::SecurityUtils.secure_compare(
      Digest::SHA256.hexdigest(left_value),
      Digest::SHA256.hexdigest(right_value)
    )
  end

  def log_failure(error)
    Rails.logger.warn("Mogadra OIDC request denied error=#{error.class}")
  end
end
