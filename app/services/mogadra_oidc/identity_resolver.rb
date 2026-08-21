class MogadraOidc::IdentityResolver
  class Error < StandardError; end

  def resolve!(claims)
    issuer = claims.fetch('iss').to_s.delete_suffix('/')
    subject = claims.fetch('sub').to_s
    email = claims.fetch('email').to_s.strip.downcase

    identity = MogadraOidcIdentity.find_by(issuer: issuer, subject: subject)
    raise Error, 'OIDC identity has not been pre-bound' unless identity

    validate_bound_identity!(identity, email)
  rescue KeyError
    raise Error, 'Required OIDC identity claim is missing'
  rescue ActiveRecord::RecordInvalid => e
    raise Error, "OIDC identity binding was rejected: #{e.record.class}"
  end

  private

  def validate_bound_identity!(identity, email)
    user = identity.user
    unless secure_equal?(identity.email, email) && secure_equal?(user.email, email) && user.accounts.active.exists?
      raise Error, 'OIDC identity no longer matches an active Chatwoot user'
    end

    identity.update!(last_authenticated_at: Time.current)
    user
  end

  def secure_equal?(left, right)
    ActiveSupport::SecurityUtils.secure_compare(
      Digest::SHA256.hexdigest(left.to_s.downcase),
      Digest::SHA256.hexdigest(right.to_s.downcase)
    )
  end
end
