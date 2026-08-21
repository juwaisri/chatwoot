class MogadraOidc::PasswordPolicy
  def self.blocked?(email:, sso_authenticated: false, configuration: MogadraOidc::Configuration.new)
    return false unless configuration.ready? && configuration.enforce_local_login?
    return false if sso_authenticated

    user = User.from_email(email.to_s.strip.downcase)
    user&.mogadra_oidc_identity.present?
  end
end
