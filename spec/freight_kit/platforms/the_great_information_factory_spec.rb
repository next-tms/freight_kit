require 'spec_helper'

describe FreightKit::Platforms::TheGreatInformationFactory do
  it { expect(described_class.required_credential_types).to(eq(%i[api])) }
  it { expect(described_class.requirements).to(eq(%i[credentials tariff])) }
  it { expect(described_class.services).to(eq(%i[standard])) }
  it { expect(described_class::API).not_to(have_key(:domain)) }
  it { expect(described_class::EVENTS.dig(:types, :delivered)).to(eq('delivered')) }

  describe '#parse_api_date' do
    let(:carrier) { FreightKit::Carriers::NumarkTransportation.allocate }
    let(:location) { FreightKit::Location.new(city: 'Los Angeles', country: ActiveUtils::Country.find('USA'), province: 'CA') }

    it { expect(carrier.__send__(:parse_api_date, '', location)).to(be_nil) }

    it do
      expect(carrier.__send__(:parse_api_date, '12/04/2026', location)).to(have_attributes(local_date: Date.new(2026, 12, 4), location:))
    end

    it do
      expect(carrier.__send__(:parse_api_date, '12/04/2026 14:30', location).date_time_with_zone).to(eq(Time.utc(2026, 12, 4, 22, 30)))
    end
  end
end
