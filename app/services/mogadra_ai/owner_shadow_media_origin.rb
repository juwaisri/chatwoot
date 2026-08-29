require 'uri'

class MogadraAi::OwnerShadowMediaOrigin
  ACTIVE_STORAGE_PATH_PREFIX = '/rails/active_storage/blobs/proxy/'.freeze

  class Invalid < StandardError; end

  def self.parse!(value)
    uri = URI.parse(value.to_s)
    valid = [
      uri.is_a?(URI::HTTPS), uri.host.present?, uri.port == 443, uri.userinfo.blank?,
      ['', '/'].include?(uri.path), uri.query.blank?, uri.fragment.blank?
    ].all?
    raise Invalid, 'owner_shadow_media_frontend_origin_invalid' unless valid

    new(uri)
  rescue URI::InvalidURIError
    raise Invalid, 'owner_shadow_media_frontend_origin_invalid'
  end

  def initialize(uri)
    @uri = uri
  end

  def to_s
    "https://#{uri.host}"
  end

  def signed_active_storage_url(file)
    url = Rails.application.routes.url_helpers.rails_service_blob_proxy_url(
      file.blob.signed_id,
      'media',
      host: uri.host,
      protocol: 'https'
    )
    signed_uri = URI.parse(url)
    valid = [
      signed_uri.is_a?(URI::HTTPS), signed_uri.host == uri.host, signed_uri.port == 443,
      signed_uri.userinfo.blank?, signed_uri.fragment.blank?, signed_uri.path.start_with?(ACTIVE_STORAGE_PATH_PREFIX)
    ].all?
    raise Invalid, 'owner_shadow_media_attachment_url_invalid' unless valid

    url
  rescue URI::InvalidURIError
    raise Invalid, 'owner_shadow_media_attachment_url_invalid'
  end

  private

  attr_reader :uri
end
