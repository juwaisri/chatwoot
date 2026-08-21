class MogadraOidcIdentity < ApplicationRecord
  belongs_to :user

  validates :issuer, :subject, :email, presence: true
  validates :user_id, uniqueness: true
  validates :subject, uniqueness: { scope: :issuer }

  before_validation :normalize_identity

  private

  def normalize_identity
    self.issuer = issuer.to_s.delete_suffix('/')
    self.email = email.to_s.strip.downcase
  end
end
