require 'spec_helper'

describe FreightKit::Carriers::XPOLogistics do
  it_behaves_like 'a carrier'

  it { expect(described_class).not_to(be_acts_as_broker) }
  it { expect(described_class).not_to(be_bol_requires_tracking_number) }
  it { expect(described_class).not_to(be_consider_bol_and_pod_documents_same) }
  it { expect(described_class).not_to(be_create_pickup_implemented) }
  it { expect(described_class).to(be_find_rates_implemented) }
  it { expect(described_class).not_to(be_find_rates_with_declared_value) }
  it { expect(described_class).to(be_find_shipment_implemented) }
  it { expect(described_class).not_to(be_pickup_number_is_tracking_number) }
  it { expect(described_class.required_credential_types).to(eq(%i[api api_key])) }
  it { expect(described_class.us_mc_number).to(eq(165_377)) }

  describe '#find_shipment' do
    subject(:search_response) { carrier.find_shipment(destination: location('97005'), references: { po_number: '12345KA11' }) }

    let(:carrier) { described_class.new([build(:api_credential, api_key: 'key'), FreightKit::Credential.new(type: :api_key, api_key: 'key')]) }
    let(:details) do
      {
        consigneeAddr: { cityName: 'Beaverton', countryCd: '', postalCd: '97005', stateCd: 'OR' },
        pkupDate: 1_308_034_800_000,
        proNbr: '222222221',
        shipperAddr: { cityName: 'Ontario', countryCd: '', postalCd: '91761', stateCd: 'CA' },
        suppRef: [{ reference: '222222221', referenceTypeCd: 'PRO#' }, { reference: '12345KA11', referenceTypeCd: 'PO' }],
        totWeight: { weight: 220, weightUom: 'Lbs' }
      }
    end
    let(:status) { json({ code: '200', data: { matchedSearchReferences: ['12345KA11'], shipmentStatusDtls: [details] } }) }
    let(:token) { json({ access_token: 'token' }) }

    def json(body) = instance_double(FreightKit::HTTPClient::Response, body: body.to_json, code: 200)
    def location(postal_code) = FreightKit::Location.new(country: ActiveUtils::Country.find('US'), postal_code:)

    before do
      allow(FreightKit::HTTPClient).to(receive_messages(get: status, post: token))
      search_response
    end

    it { expect(carrier.last_request[:url]).to(end_with('/shipments/shipment-status-details?referenceNumbers%5B%5D=12345KA11')) }
    it { expect(search_response.result.picked_up_on).to(eq(Date.new(2011, 6, 14))) }
    it { expect(search_response.result.references).to(eq(po_number: ['12345KA11'], tracking_number: ['222222221'])) }
    it { expect(search_response.result.origin).to(have_attributes(city: 'Ontario', country: ActiveUtils::Country.find('US'))) }
    it { expect(search_response.result.tracking_number).to(eq('222222221')) }
    it { expect(search_response.result.weight).to(eq(Measured::Weight.new(220, :pounds))) }

    context 'with invalid credentials' do
      let(:token) do
        body = { error: 'invalid_grant', error_description: 'Authentication failed' }.to_json

        instance_double(FreightKit::HTTPClient::Response, body:, code: 400)
      end

      it { expect(search_response.error).to(be_a(FreightKit::InvalidCredentialsError)) }
    end

    context 'without matches' do
      let(:status) { json({ code: '200', data: { shipmentStatusDtls: [], unmatchedSearchReferences: ['12345KA11'] } }) }

      it { expect(search_response.error).to(be_a(FreightKit::ShipmentNotFoundError)) }
    end
  end
end
