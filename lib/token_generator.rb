#!/usr/bin/env ruby
# frozen_string_literal: true

require 'jwt'

class TokenGenerator
  attr_accessor :env_params

  def initialize(env_params:)
    @env_params = env_params
  end

  def generate
    private_key = load_private_key
    now = Time.now.to_i

    payload = {
      'iss' => env_params[:issuer_id],
      'exp' => now + (20 * 60),
      'aud' => 'appstoreconnect-v1'
    }

    headers = {
      'kid' => env_params[:key_id],
      'alg' => 'ES256',
      'typ' => 'JWT'
    }

    JWT.encode(payload, private_key, 'ES256', headers)
  end

  private

  def load_private_key
    OpenSSL::PKey.read(env_params[:key])
  end
end

