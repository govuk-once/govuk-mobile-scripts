#!/usr/bin/env ruby
# frozen_string_literal: true

require "rspec"
require_relative "../lib/token_generator"

RSpec.describe TokenGenerator do
  DUMMY_P8_KEY = <<~PEM
-----BEGIN EC PRIVATE KEY-----
MHcCAQEEIBhWNFXeF90lyIYs46AwzPPAZw1NNz8wz+XbTa5/JAiqoAoGCCqGSM49
AwEHoUQDQgAEm64AI4DREV07aRI28h5Dis90hBhm6lE/s1AjsRPoFAogvdjT60k7
Ki4o+1rnd9UNlnsV1SKujKZlobqlXtsY8Q==
-----END EC PRIVATE KEY-----
  PEM

  let(:env_params) {
    {
      issuer_id: "4321",
      key_id: "1234",
      key: DUMMY_P8_KEY
    }
  }

  describe "#generates" do
    it "returns JWT token" do
      token = described_class.new(env_params: env_params).generate
      decoded, header = JWT.decode(
        token,
        OpenSSL::PKey::EC.new(env_params[:key]),
        true,
        algorithm: "ES256"
      )
      expect(header["alg"]).to eq("ES256")
      expect(header["kid"]).to eq(env_params[:key_id])

      expect(decoded["iss"]).to eq(env_params[:issuer_id])
      expect(decoded["aud"]).to eq("appstoreconnect-v1")
      expect(decoded["exp"]).to be > Time.now.to_i
    end
  end
end
