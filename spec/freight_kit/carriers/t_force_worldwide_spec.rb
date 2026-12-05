require 'spec_helper'

describe FreightKit::Carriers::TForceWorldwide do
  it_behaves_like 'a carrier'

  it { expect(described_class).to(be_acts_as_broker) }
  it { expect(described_class).to(be_bol_requires_tracking_number) }
  it { expect(described_class).not_to(be_consider_bol_and_pod_documents_same) }
  it { expect(described_class).to(be_create_pickup_implemented) }
  it { expect(described_class).to(be_find_rates_implemented) }
  it { expect(described_class).not_to(be_find_rates_with_declared_value) }
  it { expect(described_class).to(be_find_shipment_implemented) }
  it { expect(described_class).to(be_pickup_number_is_tracking_number) }
  it { expect(described_class.required_credential_types).to(eq(%i[api selenoid website])) }
  it { expect(described_class.valid_number_regex(:tracking_number)).to(eq(/\AUAP.{10}\z/)) }

  describe '#find_shipment' do
    subject(:search_response) { carrier.find_shipment(destination:, references: { po_number: 'Z93854' }) }

    let(:carrier) do
      selenoid = FreightKit::Credential.new(type: :selenoid, base_url: URI('http://selenoid'), browser: :chrome)

      described_class.new([build(:api_credential), selenoid, build(:api_credential, type: :website)])
    end
    let(:destination) { FreightKit::Location.new(country: ActiveUtils::Country.find('US'), postal_code: '60609') }
    let(:tracking) do
      {
        ActualPickupDate: '11/15/2012 09:03',
        Destination: 'Chicago, IL 60609',
        Origin: 'Wickliffe, KY 42087',
        PoNumber: 'Z93854',
        PrimaryReferenceBol: 'UAP0000000001',
        ProNumber: '2006193584',
        ShipmentReferenceNumber: '62744010',
        Weight: '34254.0 lb'
      }
    end
    let(:urls) { [] }

    before do
      allow(FreightKit::HTTPClient).to(receive(:get)) do |url, **|
        urls << url
        url.include?('poNumber') ? instance_double(FreightKit::HTTPClient::Response, body: tracking.to_json, code: 200) : not_found
      end

      search_response
    end

    def not_found = instance_double(FreightKit::HTTPClient::Response, code: 404)

    it { expect(search_response.result).to(have_attributes(picked_up_on: Date.new(2012, 11, 15), tracking_number: 'UAP0000000001')) }
    it { expect(search_response.result.origin).to(have_attributes(city: 'Wickliffe', postal_code: '42087', province: 'KY')) }
    it { expect(search_response.result.references).to(eq(other: ['2006193584', '62744010'], po_number: ['Z93854'])) }
    it { expect(search_response.result.weight).to(eq(Measured::Weight.new(34_254, :pounds))) }
    it { expect(urls.map { |url| URI.parse(url).query }).to(eq(['primaryReferenceBol=Z93854', 'poNumber=Z93854'])) }
  end
end
