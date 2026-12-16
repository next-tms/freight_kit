require 'spec_helper'

describe FreightKit::Carriers::ABFFreightSystem do
  let(:broker_credential) do
    FreightKit::Credential.new(
      type: :api,
      account: Faker::Number.number.to_s,
      username: Faker::Alphanumeric.alphanumeric(number: 8).upcase,
      password: Faker::Internet.password
    )
  end
  let(:tms_credential) { FreightKit::Credential.new(type: :api_key, api_key: Faker::Number.number(digits: 32).to_s) }
  let(:credentials) { [broker_credential, tms_credential] }
  let(:customer_location) do
    FreightKit::Location.new(
      contact: FreightKit::Contact.new(company_name: Faker::Company.name, email: Faker::Internet.email),
      address1: Faker::Address.street_address,
      address2: [Faker::Address.street_address, nil].sample,
      city: Faker::Address.city,
      postal_code: Faker::Address.postcode,
      province: Faker::Address.state_abbr,
      country: ActiveUtils::Country.find('US')
    )
  end

  let(:carrier) { described_class.new(credentials, customer_location:) }

  it_behaves_like 'a carrier'

  it { expect(described_class).not_to(be_acts_as_broker) }
  it { expect(described_class).not_to(be_bol_requires_tracking_number) }
  it { expect(described_class).not_to(be_consider_bol_and_pod_documents_same) }
  it { expect(described_class).not_to(be_create_pickup_implemented) }
  it { expect(described_class).to(be_find_rates_implemented) }
  it { expect(described_class).to(be_find_rates_with_declared_value) }
  it { expect(described_class).to(be_pickup_number_is_tracking_number) }
  it { expect(described_class.required_credential_types).to(eq(%i[api api_key])) }

  describe '#build_rate_request' do
    let(:accessorials) { [] }
    let(:destination) do
      FreightKit::Location.new(
        address1: Faker::Address.street_address,
        city: Faker::Address.city,
        postal_code: Faker::Address.postcode,
        province: Faker::Address.state_abbr,
        country: ActiveUtils::Country.find('US')
      )
    end
    let(:origin) do
      FreightKit::Location.new(
        address1: Faker::Address.street_address,
        city: Faker::Address.city,
        postal_code: Faker::Address.postcode,
        province: Faker::Address.state_abbr,
        country: ActiveUtils::Country.find('US')
      )
    end
    let(:packages) do
      2.times.map do
        FreightKit::Package.new(
          rand(1..9999) * 16,
          { length: rand(1..95), width: rand(1..95), height: rand(1..95) },
          :pallet,
          units: :imperial,
          quantity: 1,
          description: Faker::Lorem.words.join(' ')
        )
      end
    end
    let(:shipment) { FreightKit::Shipment.new(accessorials:, destination:, origin:, packages:) }

    let(:result) { carrier.__send__(:build_rate_request, shipment:) }

    let(:headers) { result[:headers] }
    let(:method) { result[:method] }
    let(:uri) { URI.parse(result[:url]) }

    let(:params) { Rack::Utils.parse_nested_query(uri.query) }

    it { expect(params.keys).not_to(include('LADType')) }
    it { expect(params['Acc_PALLET']).to(eq('Y')) }
    it { expect(params['Acc_SL']).to(eq('Y')) }
    it { expect(params['Acc_SS']).to(eq('Y')) }
    it { expect(params['APP_ID']).to(eq(tms_credential.api_key)) }
    it { expect(params['Class1']).to(eq(shipment.packages[0].freight_class.to_s)) }
    it { expect(params['ConsCity']).to(eq(destination.city)) }
    it { expect(params['ConsCountry']).to(eq(destination.country.code(:alpha2).value)) }
    it { expect(params['ConsState']).to(eq(destination.province)) }
    it { expect(params['ConsZip']).to(eq(destination.postal_code)) }
    it { expect(params['Cube']).to(be_present) }
    it { expect(params['FrtHght1']).to(eq(shipment.packages[0].inches(:height).to_s)) }
    it { expect(params['FrtLng1']).to(eq(shipment.packages[0].inches(:length).to_s)) }
    it { expect(params['FrtLng2']).to(eq(shipment.packages[1].inches(:length).to_s)) }
    it { expect(params['FrtLWHType']).to(eq('IN')) }
    it { expect(params['FrtWdth1']).to(eq(shipment.packages[0].inches(:width).to_s)) }
    it { expect(params['FrtWdth2']).to(eq(shipment.packages[1].inches(:width).to_s)) }
    it { expect(params['ID']).to(eq(broker_credential.username)) }
    it { expect(params['ODLongestSide']).to(be_present) }
    it { expect(params['ShipCity']).to(eq(origin.city)) }
    it { expect(params['ShipCountry']).to(eq(origin.country.code(:alpha2).value)) }
    it { expect(params['ShipDay']).to(be_present) }
    it { expect(params['ShipMonth']).to(be_present) }
    it { expect(params['ShipState']).to(eq(origin.province)) }
    it { expect(params['ShipYear']).to(be_present) }
    it { expect(params['ShipZip']).to(eq(origin.postal_code)) }
    it { expect(params['TPBAddr']).to(eq([customer_location.address1, customer_location.address2].compact.join(', '))) }
    it { expect(params['TPBAff']).to(eq('Y')) }
    it { expect(params['TPBCity']).to(eq(customer_location.city)) }
    it { expect(params['TPBCountry']).to(eq(customer_location.country.code(:alpha2).value)) }
    it { expect(params['TPBPay']).to(eq('Y')) }
    it { expect(params['TPBState']).to(eq(customer_location.province)) }
    it { expect(params['TPBZip']).to(eq(customer_location.postal_code)) }
    it { expect(params['UnitNo1']).to(eq(shipment.packages[0].quantity.to_s)) }
    it { expect(params['UnitNo2']).to(eq(shipment.packages[1].quantity.to_s)) }
    it { expect(params['UnitType1']).to(eq('PLT')) }
    it { expect(params['UnitType2']).to(eq('PLT')) }
    it { expect(params['Wgt1']).to(eq(shipment.packages[0].pounds(:total).to_s)) }
    it { expect(params['Wgt2']).to(eq(shipment.packages[1].pounds(:total).to_s)) }

    %i[church_delivery inside_delivery liftgate_delivery residential_delivery restaurant_delivery].each do |accessorial|
      context "when shipment.accessorials.include?(:#{accessorial})" do
        let(:accessorials) { [accessorial] }

        it { expect(params.keys).not_to(include('Acc_CUL')) }
      end
    end

    %i[church_pickup inside_pickup liftgate_pickup residential_pickup restaurant_pickup].each do |accessorial|
      context "when shipment.accessorials.include?(:#{accessorial})" do
        let(:accessorials) { [accessorial] }

        it { expect(params.keys).not_to(include('Acc_SL')) }
      end
    end

    %i[
      church_delivery
      military_site_delivery
      school_delivery
      storage_facility_delivery
      university_delivery
    ].each do |accessorial|
      context "when shipment.accessorials.include?(:#{accessorial})" do
        let(:accessorials) { [accessorial] }

        it { expect(params['Acc_LAD']).to(eq('Y')) }
        it { expect(params['LADType']).to(be_present) }
      end
    end

    context 'when shipment.accessorials.include?(:liftgate_delivery)' do
      let(:accessorials) { %i[liftgate_delivery] }

      it { expect(params['Acc_GRD_DEL']).to(eq('Y')) }
    end

    context 'when not shipment.packages.map(&:packaging).all?(&:pallet?)' do
      let(:packages) do
        [
          FreightKit::Package.new(
            rand(1..9999) * 16,
            { length: rand(96..199), width: rand(1..199), height: rand(1..199) },
            :box,
            units: :imperial,
            quantity: 1,
            description: Faker::Lorem.words.join(' ')
          )
        ]
      end

      it { expect(params.keys).not_to(include('Acc_PALLET')) }
      it { expect(params['UnitType1']).to(eq('BX')) }
    end

    context 'when longest_dimension_in >= 96' do
      let(:packages) do
        rand(1..9).times.map do
          FreightKit::Package.new(
            rand(1..9999) * 16,
            { length: rand(96..335), width: rand(1..100), height: rand(1..50) },
            %i[box pallet].sample,
            units: :imperial,
            quantity: 1,
            description: Faker::Lorem.words.join(' ')
          )
        end
      end

      it { expect(params['Acc_OD']).to(eq('Y')) }
    end

    context 'when longest_dimension_in >= 336' do
      let(:packages) do
        rand(1..9).times.map do
          FreightKit::Package.new(
            rand(1..9999) * 16,
            { length: rand(336..9_999), width: rand(1..100), height: rand(1..50) },
            %i[box pallet].sample,
            units: :imperial,
            quantity: 1,
            description: Faker::Lorem.words.join(' ')
          )
        end
      end

      it { expect(params['Acc_CAP']).to(eq('Y')) }
      it { expect(params['Acc_OD']).to(eq('Y')) }
    end
  end

  describe '#parse_rate_response' do
    subject(:rates) { carrier.__send__(:parse_rate_response, shipment: nil, response:).rates }

    let(:response) do
      {
        advertisedduedate: '2026-12-08',
        charge: '250.00',
        guaranteedoptions: {
          option: [
            { guaranteedbytime: '1700', guaranteedcharge: '300.00', guaranteeddeldate: '2026-12-08' },
            { guaranteedbytime: '1200', guaranteedcharge: '320.00', guaranteeddeldate: '2026-12-08' }
          ]
        },
        includedcharges: { overdimension: nil },
        numerrors: '0',
        quoteid: 'LFC4NS3386',
        shipdate: '2026-12-04'
      }
    end

    it { expect(rates.map(&:service_name)).to(eq(%i[standard guaranteed_ltl guaranteed_ltl_am])) }
    it { expect(rates.map(&:transit_days)).to(all(be(2))) }

    { '3' => FreightKit::ResponseError, '93' => FreightKit::InvalidCredentialsError }.each do |code, error|
      context "with error code #{code}" do
        subject(:rate_response) { carrier.__send__(:parse_rate_response, shipment: nil, response:) }

        let(:response) { { error: { errorcode: code, errormessage: 'Oops' }, numerrors: '1' } }

        it { expect(rate_response.error).to(be_a(error).and(have_attributes(message: 'Oops'))) }
      end
    end
  end

  describe '#pod' do
    subject(:document_response) { carrier.pod(pro) }

    let(:first_page) { instance_double(FreightKit::HTTPClient::Response, body: 'PNG', code: 200, content_type: 'image/png') }
    let(:list) { instance_double(FreightKit::HTTPClient::Response, parsed_response: MultiXML.parse(xml)) }
    let(:pro) { '150500205' }
    let(:second_page) { instance_double(FreightKit::HTTPClient::Response, body: '%PDF', code: 200, content_type: 'application/pdf') }
    let(:url) { URI.parse(carrier.last_request[:url]) }

    let(:parts) do
      [
        FreightKit::DocumentResponse::Part.new(content_type: 'image/png', data: 'PNG'),
        FreightKit::DocumentResponse::Part.new(content_type: 'application/pdf', data: '%PDF')
      ]
    end

    let(:params) do
      { 'APP_ID' => tms_credential.api_key, 'DocType' => 'DR', 'ID' => broker_credential.username, 'RefNum' => pro, 'RefType' => 'A' }
    end

    let(:xml) do
      <<~XML
        <ABF>
          <DOCUMENTS>
            <DOCUMENT><TYPE>BOL</TYPE><PAGES><PAGE>https://apps.abf.com/work/bol.png</PAGE></PAGES></DOCUMENT>
            <DOCUMENT>
              <TYPE>DR</TYPE>
              <PAGES><PAGE>https://apps.abf.com/work/dr1.png</PAGE><PAGE>https://apps.abf.com/work/dr2.png</PAGE></PAGES>
            </DOCUMENT>
          </DOCUMENTS>
          <NUMERRORS>0</NUMERRORS>
        </ABF>
      XML
    end

    before do
      allow(FreightKit::HTTPClient).to(receive(:get).and_return(list, first_page, second_page))
      document_response
    end

    it { expect(FreightKit::HTTPClient).to(have_received(:get).with('https://apps.abf.com/work/dr1.png', proxy_url: nil)) }
    it { expect(FreightKit::HTTPClient).to(have_received(:get).with('https://apps.abf.com/work/dr2.png', proxy_url: nil)) }
    it { expect(document_response).to(have_attributes(error: nil, parts:)) }
    it { expect(Rack::Utils.parse_query(url.query)).to(eq(params)) }
    it { expect(url.path).to(eq('/xml/docretxml.asp')) }

    context 'when a page fails to download' do
      subject(:document_response) { nil }

      let(:second_page) { instance_double(FreightKit::HTTPClient::Response, body: 'Gone', code: 404) }

      it { expect { carrier.pod(pro) }.to(raise_error(FreightKit::HTTPError)) }
    end

    context 'without the document' do
      let(:xml) { '<ABF><DOCUMENTS><DOCUMENT><TYPE>BOL</TYPE><PAGES><PAGE>https://apps.abf.com/work/bol.png</PAGE></PAGES></DOCUMENT></DOCUMENTS><NUMERRORS>0</NUMERRORS></ABF>' }

      it { expect(document_response).to(have_attributes(error: be_a(FreightKit::DocumentNotFoundError), parts: [])) }
    end

    {
      '3' => FreightKit::ResponseError,
      '9' => FreightKit::DocumentNotFoundError,
      '15' => FreightKit::ShipmentNotFoundError,
      '93' => FreightKit::InvalidCredentialsError
    }.each do |code, error|
      context "with error code #{code}" do
        let(:xml) { "<ABF><ERRORS><ERRORCODE>#{code}</ERRORCODE><ERRORMESSAGE>Oops</ERRORMESSAGE></ERRORS><NUMERRORS>1</NUMERRORS></ABF>" }

        it { expect(document_response.error).to(be_a(error).and(have_attributes(message: 'Oops'))) }
        it { expect(FreightKit::HTTPClient).to(have_received(:get).once) }
      end
    end
  end

  describe '#scanned_bol' do
    subject(:document_response) { carrier.scanned_bol('150500205') }

    let(:download) { instance_double(FreightKit::HTTPClient::Response, body: 'PNG', code: 200, content_type: 'image/png') }
    let(:list) { instance_double(FreightKit::HTTPClient::Response, parsed_response: MultiXML.parse(xml)) }
    let(:xml) { '<ABF><DOCUMENTS><DOCUMENT><TYPE>BOL</TYPE><PAGES><PAGE>https://apps.abf.com/work/bol.png</PAGE></PAGES></DOCUMENT></DOCUMENTS><NUMERRORS>0</NUMERRORS></ABF>' }

    before do
      allow(FreightKit::HTTPClient).to(receive(:get).and_return(list, download))
      document_response
    end

    it { expect(FreightKit::HTTPClient).to(have_received(:get).with('https://apps.abf.com/work/bol.png', proxy_url: nil)) }
    it { expect(document_response.parts).to(eq([FreightKit::DocumentResponse::Part.new(content_type: 'image/png', data: 'PNG')])) }
    it { expect(Rack::Utils.parse_query(URI.parse(carrier.last_request[:url]).query)).to(include('DocType' => 'BOL')) }
  end
end
