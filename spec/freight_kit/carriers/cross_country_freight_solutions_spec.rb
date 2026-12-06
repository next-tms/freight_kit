require 'spec_helper'

describe FreightKit::Carriers::CrossCountryFreightSolutions do
  it_behaves_like 'a carrier'

  it { expect(described_class).not_to(be_acts_as_broker) }
  it { expect(described_class).not_to(be_bol_requires_tracking_number) }
  it { expect(described_class).not_to(be_consider_bol_and_pod_documents_same) }
  it { expect(described_class).to(be_create_pickup_implemented) }
  it { expect(described_class).to(be_find_rates_implemented) }
  it { expect(described_class).not_to(be_find_rates_with_declared_value) }
  it { expect(described_class).to(be_find_shipment_implemented) }
  it { expect(described_class).not_to(be_pickup_number_is_tracking_number) }
  it { expect(described_class.minimum_length_for_overlength_fees).to(eq(Measured::Length.new(8, :feet))) }
  it { expect(described_class.required_credential_types).to(eq(%i[api_key])) }
  it { expect(described_class.us_mc_number).to(eq(209_657)) }

  describe '#build_accessorials' do
    subject(:accessorials) { described_class.allocate.__send__(:build_accessorials, shipment:) }

    let(:package) { FreightKit::Package.new(480, { length:, width: 40, height: 40 }, :pallet, units: :imperial, quantity: 2) }
    let(:shipment) { FreightKit::Shipment.new(accessorials: [], packages: [package]) }

    context 'with a package shorter than 8 feet' do
      let(:length) { 95 }

      it { is_expected.to(be_empty) }
    end

    context 'with a package that rounds up to 8 feet' do
      let(:length) { 95.5 }

      it { is_expected.to(eq([{ Code: 'EXLEN', Factor: 96 }, { Code: 'EXLEN', Factor: 96 }])) }
    end
  end

  describe '#commit' do
    subject(:commit) { carrier.__send__(:commit, :rates, { headers: {}, method: :post, url: 'https://api.ccfs.com' }) }

    let(:carrier) { described_class.new([FreightKit::Credential.new(type: :api_key, api_key: 'key')]) }

    before do
      response = instance_double(FreightKit::HTTPClient::Response, body: { Message: message }.to_json, code:)
      allow(FreightKit::HTTPClient).to(receive(:request).and_return(response))
    end

    context 'when the API key is inactive' do
      let(:code) { 401 }
      let(:message) { 'API key is inactive' }

      it { expect { commit }.to(raise_error(FreightKit::InvalidCredentialsError, message)) }
    end

    context 'when the IP address is not allowed' do
      let(:code) { 403 }
      let(:message) { 'Not allowed from IP 193.32.127.133' }

      it { expect { commit }.to(raise_error(FreightKit::InvalidCredentialsError, message)) }
    end

    context 'with another error' do
      let(:code) { 500 }
      let(:message) { 'An error has occurred.' }

      it { expect { commit }.to(raise_error(FreightKit::ResponseError, message)) }
    end
  end

  describe '#find_shipment' do
    subject(:search_response) { carrier.find_shipment(destination:, origin:, pickup_on:, references: { bol_number: '68408' }) }

    let(:carrier) { described_class.new(FreightKit::Credential.new(type: :api_key, api_key: 'key')) }
    let(:destination) { FreightKit::Location.new(country: ActiveUtils::Country.find('US'), postal_code: '81625') }
    let(:origin) { FreightKit::Location.new(country: ActiveUtils::Country.find('US'), postal_code: '90039') }
    let(:pickup_on) { Date.new(2026, 11, 17) }
    let(:tracks) do
      [
        {
          ConsigneeAddress: { City: 'CRAIG', State: 'CO', Zip: '81625' },
          DeliveryDate: '2026-12-01T06:40:00-07:00',
          FreightBillNum: 'A8433278',
          PickupDate: '2026-11-17T00:00:00-06:00',
          PrimaryReferenceNum: '68408',
          ProNum: '5056493',
          Reference: [
            { Number: '5056493', Type: 'Pro Num' },
            { Number: '68408', Type: 'Reference Num' },
            { Number: '26837', Type: 'Reference Num' }
          ],
          ShipperAddress: { City: 'LOS ANGELES', Country: 'US', State: 'CA', Zip: '90039' },
          TotalWeight: 224.0
        }
      ]
    end

    before do
      response = instance_double(FreightKit::HTTPClient::Response, body: tracks.to_json, code: 200)
      allow(FreightKit::HTTPClient).to(receive(:request).and_return(response))
      search_response
    end

    it { expect(carrier.last_request[:query]).to(eq(BeginDate: '2026-11-14', EndDate: '2026-11-20', ReferenceNum: '68408')) }
    it { expect(search_response.result).to(have_attributes(delivered_on: Date.new(2026, 12, 1), picked_up_on: Date.new(2026, 11, 17))) }
    it { expect(search_response.result.references).to(eq(other: ['68408', '26837', 'A8433278', '68408'], tracking_number: ['5056493'])) }
    it { expect(search_response.result.destination).to(have_attributes(city: 'Craig', postal_code: '81625')) }
    it { expect(search_response.result.tracking_number).to(eq('5056493')) }
    it { expect(search_response.result.weight).to(eq(Measured::Weight.new(224, :pounds))) }

    context 'with a pickup more than 3 days away' do
      let(:pickup_on) { Date.new(2026, 11, 21) }

      it { expect(search_response.error).to(be_a(FreightKit::ShipmentNotFoundError)) }
    end

    context 'without a pickup date' do
      subject(:search_response) { carrier.find_shipment(origin:, references: ['68408']) }

      it { expect(carrier.last_request[:query]).to(include(BeginDate: (Date.current - 6).iso8601, EndDate: Date.current.iso8601)) }
    end
  end

  describe '#parse_rate_response' do
    subject(:rate) { described_class.allocate.__send__(:parse_rate_response, shipment: nil, response:).rates.first }

    let(:response) do
      {
        'AccessorialCharge' => 63.5,
        'BaseCharge' => 150.33,
        'EarliestDeliveryDate' => '2024-08-20T00:00:00-05:00',
        'FuelCharge' => 48.11,
        'HighCostCharge' => 0.0,
        'Message' => '',
        'MinCharge' => 108.0,
        'PickupDate' => '2024-08-19T00:00:00-05:00',
        'QuoteExpiryDate' => '2024-09-18T00:00:00-05:00',
        'QuoteNum' => 'QA60482338',
        'TotalCharge' => 261.94
      }
    end

    it { expect(rate.prices.map(&:description)).to(eq(['AccessorialCharge', 'BaseCharge', 'FuelCharge', 'HighCostCharge'])) }
    it { expect(rate.total_cents).to(eq(26_194)) }

    context 'when the charges do not add up to `TotalCharge`' do
      before { response.merge!('TotalCharge' => 262.94) }

      it { expect(rate.prices.last.cents).to(eq(100)) }
      it { expect(rate.prices.last.description).to(eq('Unitemized charges')) }
      it { expect(rate.total_cents).to(eq(26_294)) }
    end

    context 'with fractions of a cent' do
      before do
        response.merge!('AccessorialCharge' => 0.29, 'BaseCharge' => 108.006, 'FuelCharge' => 314.81080000000003, 'TotalCharge' => 423.11)
      end

      it { expect(rate.prices.map(&:cents)).to(eq([29, 10_801, 31_481, 0])) }
    end

    context 'when the rating profile is not active' do
      subject(:error) { described_class.allocate.__send__(:parse_rate_response, shipment: nil, response:).error }

      before { response.merge!('Message' => 'Rating profile is not active', 'TotalCharge' => 0.0) }

      it { is_expected.to(be_a(FreightKit::InvalidCredentialsError)) }
    end

    context 'when the lane is not accepted' do
      subject(:error) { described_class.allocate.__send__(:parse_rate_response, shipment: nil, response:).error }

      let(:message) { 'We do not accept shipments from 91745 to 94545 at this time; please call Customer Service for assistance.' }

      before do
        response.merge!(
          {
            'AccessorialCharge' => 0.0,
            'BaseCharge' => 0.0,
            'EarliestDeliveryDate' => '2024-08-19T00:00:00-05:00',
            'FuelCharge' => 0.0,
            'Message' => message,
            'TotalCharge' => 0.0
          }
        )
      end

      it { expect(error.message).to(eq(message)) }
      it { is_expected.to(be_a(FreightKit::UnserviceableError)) }
    end

    context 'with a zero `TotalCharge` and no message' do
      subject(:error) { described_class.allocate.__send__(:parse_rate_response, shipment: nil, response:).error }

      before { response.merge!('TotalCharge' => 0.0) }

      it { expect(error.message).to(eq('Cost is zero')) }
      it { is_expected.to(be_a(FreightKit::ResponseError)) }
    end
  end
end
