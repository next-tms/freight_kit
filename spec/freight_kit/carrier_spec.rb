require 'spec_helper'

describe FreightKit::Carrier do
  describe '#initialize' do
    subject(:carrier_class) { FreightKit::Carriers::SoutheasternFreightLines }

    it { expect { carrier_class.new([]) }.to(raise_error(ArgumentError, /type\(s\) missing: api/)) }
    it { expect { carrier_class.new([build(:api_credential)]) }.not_to(raise_error) }
    it { expect { carrier_class.new(build(:api_credential)) }.not_to(raise_error) }
    it { expect { carrier_class.new(nil) }.to(raise_error(ArgumentError, /must be a Credential/)) }
    it { expect { carrier_class.new(['api']) }.to(raise_error(ArgumentError, /must be a Credential/)) }
  end
end
