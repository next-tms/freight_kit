require 'spec_helper'

describe FreightKit::Credential do
  describe '#initialize' do
    it { expect { described_class.new(password: 1, type: :api) }.to(raise_error(ArgumentError, /must be a String/)) }
    it { expect { described_class.new(password: '', type: :api) }.to(raise_error(FreightKit::InvalidCredentialsError, /`password` cannot be blank/)) }
    it { expect { described_class.new(password: 'password') }.to(raise_error(ArgumentError, /`type` cannot be blank/)) }
  end
end
