class Api::V1::Accounts::Conversations::MogadraAiBurstContentsController < Api::V1::Accounts::Conversations::BaseController
  rescue_from MogadraAi::BurstContentConfiguration::UnreadyError, with: :render_unready
  rescue_from MogadraAi::BurstContentService::Forbidden, with: :render_forbidden
  rescue_from MogadraAi::BurstContentService::VerificationFailed, with: :render_unready

  def show
    raise MogadraAi::BurstContentService::InvalidRequest, 'burst_content_query_invalid' if request.request_parameters.present?

    render json: burst_content_service.perform(raw_query: request.query_string)
  rescue MogadraAi::BurstContentService::MemberNotFound => e
    render_error(e.message, :not_found)
  rescue MogadraAi::BurstContentService::InvalidRequest,
         MogadraAi::BurstContentService::MemberRejected,
         MogadraAi::BurstContentService::ResponseTooLarge => e
    render_error(e.message, :unprocessable_entity)
  end

  private

  def burst_content_service
    configuration = MogadraAi::BurstContentConfiguration.load!
    MogadraAi::BurstContentService.new(
      conversation: @conversation,
      actor: Current.user,
      configuration: configuration
    )
  end

  def render_error(code, status)
    render json: { error: code }, status: status
  end

  def render_unready
    render_error('mogadra_ai_burst_content_unready', :service_unavailable)
  end

  def render_forbidden
    render_error('burst_content_actor_forbidden', :forbidden)
  end
end
