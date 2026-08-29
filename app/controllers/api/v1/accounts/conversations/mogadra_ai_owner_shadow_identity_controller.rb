class Api::V1::Accounts::Conversations::MogadraAiOwnerShadowIdentityController < Api::V1::Accounts::Conversations::BaseController
  rescue_from MogadraAi::OwnerShadowReadConfiguration::UnreadyError, with: :render_unready
  rescue_from MogadraAi::OwnerShadowIdentityService::Forbidden, with: :render_forbidden

  def show
    raise MogadraAi::OwnerShadowIdentityService::InvalidRequest, 'owner_shadow_identity_query_invalid' if request.request_parameters.present?

    response.set_header('Cache-Control', 'no-store')
    render json: identity_service.perform(raw_query: request.query_string)
  rescue MogadraAi::OwnerShadowIdentityService::InvalidRequest,
         MogadraAi::OwnerShadowIdentityService::IdentityRejected => e
    render_error(e.message, :unprocessable_entity)
  end

  private

  def identity_service
    MogadraAi::OwnerShadowIdentityService.new(
      conversation: @conversation,
      actor: Current.user,
      configuration: MogadraAi::OwnerShadowReadConfiguration.load!
    )
  end

  def render_error(code, status)
    render json: { error: code }, status: status
  end

  def render_unready
    render_error('mogadra_ai_owner_shadow_identity_unready', :service_unavailable)
  end

  def render_forbidden
    render_error('owner_shadow_identity_actor_forbidden', :forbidden)
  end
end
