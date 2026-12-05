require 'spec_helper'

describe FreightKit::Carriers::Saia do
  it_behaves_like 'a carrier'

  it { expect(described_class).not_to(be_acts_as_broker) }
  it { expect(described_class).not_to(be_bol_requires_tracking_number) }
  it { expect(described_class).not_to(be_consider_bol_and_pod_documents_same) }
  it { expect(described_class).not_to(be_create_pickup_implemented) }
  it { expect(described_class).to(be_find_rates_implemented) }
  it { expect(described_class).to(be_find_rates_with_declared_value) }
  it { expect(described_class).to(be_find_shipment_implemented) }
  it { expect(described_class).not_to(be_pickup_number_is_tracking_number) }
  it { expect(described_class.required_credential_types).to(eq(%i[api])) }

  describe '#find_shipment' do
    subject(:search_response) { carrier.find_shipment(destination:, origin:, references: ['19318']) }

    let(:carrier) { described_class.new(build(:api_credential)) }
    let(:destination) { FreightKit::Location.new(country: ActiveUtils::Country.find('US'), postal_code: '78701') }
    let(:messages) { {} }
    let(:other) { { code: 'DNF', pro_number: '0' } }
    let(:origin) { FreightKit::Location.new(country: ActiveUtils::Country.find('US'), postal_code: '98101-1234') }
    let(:result) do
      {
        bl_number: '19318',
        consignee: { city: 'AUSTIN', state: 'TX', zipcode: '78701' },
        pickup_date_time: '2026-11-02 09:30:00',
        po_number: 'NS',
        pro_number: '1234567890',
        shipper: { address1: '1 MAIN ST ', city: 'SEATTLE', state: 'wa', zipcode: '98101' },
        shipping_weight: '480'
      }
    end

    before do
      allow(FreightKit::SoapClient).to(receive(:new)) do |call_args:, soap_operation:, **|
        messages[soap_operation] = call_args[:message][:request]
        body = soap_operation == :get_by_bl_number ? result : other

        instance_double(FreightKit::SoapClient, call: { "#{soap_operation}_response": { "#{soap_operation}_result": body } })
      end
    end

    it { expect(search_response.error).to(be_nil) }
    it { expect(search_response.result).to(have_attributes(picked_up_on: Date.new(2026, 11, 2), references: { bol_number: ['19318'] })) }
    it { expect(search_response.result.origin).to(have_attributes(address1: '1 Main St', postal_code: '98101', province: 'WA')) }
    it { expect(search_response.result.tracking_number).to(eq('1234567890')) }
    it { expect(search_response.result.weight).to(eq(Measured::Weight.new(480, :pounds))) }

    it do
      search_response
      expect(messages.keys).to(eq(%i[get_by_bl_number get_by_po_number get_by_shipper_number]))
    end

    it do
      search_response
      expect(messages[:get_by_po_number]).to(include(DestinationZipcode: '78701', OriginZipcode: '98101', PONumber: '19318'))
    end

    context 'with an error' do
      let(:other) { { code: 'E99', message: 'Service unavailable', pro_number: '0' } }

      it { expect(search_response.error).to(be_a(FreightKit::ResponseError).and(have_attributes(message: 'Service unavailable'))) }
    end

    context 'with invalid credentials' do
      let(:other) { { code: 'AUTH', message: 'Invalid user ID or password', pro_number: '0' } }

      it { expect(search_response.error).to(be_a(FreightKit::InvalidCredentialsError)) }
    end

    context 'without an account' do
      let(:carrier) { described_class.new(FreightKit::Credential.new(password: 'password', type: :api, username: 'user')) }

      it { expect(search_response.error).to(be_a(FreightKit::InvalidCredentialsError)) }
    end

    context 'without an origin' do
      let(:origin) { nil }

      it { expect(search_response.error).to(be_a(FreightKit::ShipmentNotFoundError)) }
    end
  end

  describe '#find_tracking_info' do
    subject(:tracking_response) { described_class.new(build(:api_credential)).find_tracking_info('1234567890') }

    let(:soap_client) { instance_double(FreightKit::SoapClient, call: { get_by_pro_number_response: { get_by_pro_number_result: {} } }) }

    before { allow(FreightKit::SoapClient).to(receive(:new).with(hash_including(soap_operation: :get_by_pro_number)).and_return(soap_client)) }

    it { expect(tracking_response.error).to(be_a(FreightKit::ShipmentNotFoundError)) }
  end
end
