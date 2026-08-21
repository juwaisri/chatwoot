class MogadraOidcSession < ApplicationRecord
  belongs_to :user

  validates :issuer, :sid, :last_authenticated_at, presence: true
  validates :sid, uniqueness: { scope: :issuer }

  before_validation :normalize_issuer

  private

  def normalize_issuer
    self.issuer = issuer.to_s.delete_suffix('/')
  end
end
