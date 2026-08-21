class MogadraOidc::SessionRegistry
  class Error < StandardError; end

  def record!(claims:, user:)
    sid = claims['sid'].to_s
    return if sid.blank?

    issuer = claims.fetch('iss').to_s.delete_suffix('/')
    session = MogadraOidcSession.find_or_initialize_by(issuer: issuer, sid: sid)
    raise Error, 'OIDC session is already associated with another user' if session.persisted? && session.user_id != user.id

    session.update!(user: user, last_authenticated_at: Time.current)
  rescue KeyError, ActiveRecord::RecordInvalid, ActiveRecord::RecordNotUnique
    raise Error, 'OIDC session could not be recorded'
  end

  def resolve_user(claims)
    issuer = claims.fetch('iss').to_s.delete_suffix('/')
    subject = claims['sub'].to_s
    return MogadraOidcIdentity.find_by(issuer: issuer, subject: subject)&.user if subject.present?

    sid = claims['sid'].to_s
    MogadraOidcSession.find_by(issuer: issuer, sid: sid)&.user if sid.present?
  rescue KeyError
    nil
  end
end
