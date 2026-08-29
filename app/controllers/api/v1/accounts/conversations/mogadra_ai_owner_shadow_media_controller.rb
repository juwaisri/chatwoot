class Api::V1::Accounts::Conversations::MogadraAiOwnerShadowMediaController < Api::V1::Accounts::Conversations::BaseController
  rescue_from MogadraAi::OwnerShadowReadConfiguration::UnreadyError, with: :render_unready
  rescue_from MogadraAi::OwnerShadowMediaService::Forbidden, with: :render_forbidden

  def show
    raise MogadraAi::OwnerShadowMediaService::InvalidRequest, 'owner_shadow_media_query_invalid' if request.request_parameters.present?

    response.set_header('Cache-Control', 'no-store')
    render json: media_service.perform(raw_query: request.query_string)
  rescue MogadraAi::OwnerShadowMediaService::MemberNotFound => e
    render_error(e.message, :not_found)
  rescue MogadraAi::OwnerShadowMediaService::InvalidRequest,
         MogadraAi::OwnerShadowMediaService::MemberRejected,
         MogadraAi::OwnerShadowMediaService::ResponseTooLarge => e
    render_error(e.message, :unprocessable_entity)
  end

  private

  def media_service
    configuration = MogadraAi::OwnerShadowReadConfiguration.load!
    MogadraAi::OwnerShadowMediaService.new(
      conversation: @conversation,
      actor: Current.user,
      configuration: configuration,
      frontend_origin: MogadraAi::OwnerShadowReadConfiguration.frontend_origin!
    )
  end

  def render_error(code, status)
    render json: { error: code }, status: status
  end

  def render_unready
    render_error('mogadra_ai_owner_shadow_media_unready', :service_unavailable)
  end

  def render_forbidden
    render_error('owner_shadow_media_actor_forbidden', :forbidden)
  end
end
