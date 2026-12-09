require 'spec_helper'

describe FreightKit::Carriers::SoutheasternFreightLines do
  let(:credentials) do
    FreightKit::Credential.new(
      type: :api,
      account: Faker::Number.number(digits: 9).to_s,
      username: Faker::Internet.username.upcase,
      password: Faker::Internet.password
    )
  end
  let(:customer_location) do
    FreightKit::Location.new(
      contact: FreightKit::Contact.new(company_name: Faker::Company.name, email: Faker::Internet.email),
      address1: Faker::Address.street_address,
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
  it { expect(described_class).to(be_find_shipment_implemented) }
  it { expect(described_class).not_to(be_pickup_number_is_tracking_number) }
  it { expect(described_class.required_credential_types).to(eq(%i[api])) }

  describe '#find_shipment' do
    subject(:search_response) { carrier.find_shipment(destination:, origin:, references: ['001002592209']) }

    let(:destination) { FreightKit::Location.new(country: ActiveUtils::Country.find('US'), postal_code: '24592') }
    let(:origin) { FreightKit::Location.new(country: ActiveUtils::Country.find('US'), postal_code: '23231-1234') }
    let(:queries) { [] }
    let(:tracing) do
      <<~XML
        <root>
          <pro>
            <proNumber>123456789</proNumber>
            <pickupDate>05/04/2023</pickupDate>
            <billOfLadingNumber>001002592209</billOfLadingNumber>
            <purchaseOrderNumber/>
            <shipper><city>RICHMOND</city><state>VA</state><zip>23231</zip></shipper>
            <consignee><city>S BOSTON</city><state>VA</state><zip>24592</zip></consignee>
            <weight>150</weight>
          </pro>
        </root>
      XML
    end

    before do
      allow(FreightKit::HTTPClient).to(receive(:get)) do |url, **|
        queries << Rack::Utils.parse_query(URI.parse(url).query)
        body = queries.last['Type'] == 'BL' ? tracing : '<root><error>No records found</error></root>'

        instance_double(FreightKit::HTTPClient::Response, body:, code: 200)
      end

      search_response
    end

    it { expect(FreightKit::HTTPClient).to(have_received(:get).with(anything, hash_including(headers: { Accept: 'application/xml' })).twice) }
    it { expect(queries.pluck('Type')).to(eq(['BL', 'PO'])) }
    it { expect(queries.first).to(include('output' => 'XML', 'RefNum1' => '001002592209', 'ZipCode' => '23231')) }
    it { expect(search_response.result.picked_up_on).to(eq(Date.new(2023, 5, 4))) }
    it { expect(search_response.result.references).to(eq(bol_number: ['001002592209'])) }
    it { expect(search_response.result.destination).to(have_attributes(city: 'S Boston', postal_code: '24592', province: 'VA')) }
    it { expect(search_response.result.tracking_number).to(eq('123456789')) }
    it { expect(search_response.result.weight).to(eq(Measured::Weight.new(150, :pounds))) }

    context 'without an origin' do
      let(:origin) { nil }

      it { expect(queries.first).to(include('ZipCode' => '24592')) }
    end
  end

  describe '#find_rates' do
    subject(:rate_response) { carrier.find_rates(shipment:) }

    let(:location) { FreightKit::Location.new(city: 'Richmond', country: ActiveUtils::Country.find('US'), postal_code: '23231', province: 'VA') }
    let(:package) { FreightKit::Package.new(500 * 16, { height: 48, length: 48, width: 40 }, :pallet, quantity: 1, units: :imperial) }
    let(:pending) { { errorMessage: 'Quote has not yet been processed' } }
    let(:poll_responses) { polls.map { |body| instance_double(response_class, body: body.to_json, code: 200) } }
    let(:polls) { [quote] }
    let(:quote) do
      {
        details: [
          { charges: '500.00', description: 'CLASS 50 ', typeCharge: 'CHG' },
          { charges: '100.00', description: 'DISCOUNT', typeCharge: 'DSC' },
          { charges: '400.00', description: 'TOTAL', typeCharge: 'TTL' }
        ],
        quoteNumber: '12345',
        rateQuote: '400.00',
        transitTime: '2'
      }
    end
    let(:response_class) { FreightKit::HTTPClient::Response }
    let(:shipment) { FreightKit::Shipment.new(accessorials: [], destination: location, origin: location, packages: [package]) }
    let(:submit) { { detailQuoteLocation: 'https:\/\/www.sefl.com\/quote\/12345' } }
    let(:submit_body) { submit.to_json }
    let(:submit_code) { 200 }

    before do
      allow(carrier).to(receive(:sleep))
      allow(FreightKit::HTTPClient).to(receive(:get).and_return(*poll_responses))
      allow(FreightKit::HTTPClient).to(receive(:post).and_return(instance_double(response_class, body: submit_body, code: submit_code)))

      rate_response
    end

    it { expect(FreightKit::HTTPClient).to(have_received(:get).with('https://www.sefl.com/quote/12345', anything).once) }
    it { expect(carrier).not_to(have_received(:sleep)) }
    it { expect(rate_response.error).to(be_nil) }
    it { expect(rate_response.rates.first.estimate_reference).to(eq('12345')) }
    it { expect(rate_response.rates.first.prices.map(&:cents)).to(eq([50_000, -10_000])) }
    it { expect(rate_response.rates.first.prices.map(&:description)).to(eq(['CLASS 50', 'DISCOUNT'])) }
    it { expect(rate_response.rates.first.transit_days).to(eq(2)) }

    context 'when the quote is pending' do
      let(:polls) { [pending, pending, quote] }

      it { expect(carrier).to(have_received(:sleep).with(0.5)) }
      it { expect(carrier).to(have_received(:sleep).with(1)) }
      it { expect(carrier).to(have_received(:sleep).twice) }
      it { expect(rate_response.rates.first.estimate_reference).to(eq('12345')) }
    end

    context 'when the quote stays pending' do
      let(:polls) { [pending] }

      it { expect(FreightKit::HTTPClient).to(have_received(:get).exactly(described_class::QUOTE_WAITS.size + 1).times) }
      it { expect(carrier).to(have_received(:sleep).exactly(described_class::QUOTE_WAITS.size).times) }
      it { expect(rate_response.error).to(be_a(FreightKit::ResponseError)) }
      it { expect(rate_response.error.message).to(eq('Quote not ready after 55.5 seconds')) }
    end

    context 'when the submission is not JSON' do
      let(:submit_body) { '<html></html>' }

      it { expect(carrier).not_to(have_received(:sleep)) }
      it { expect(rate_response.error.message).to(eq('Unknown response')) }
    end

    context 'when the credentials are invalid' do
      let(:submit_body) { '' }
      let(:submit_code) { 401 }

      it { expect(FreightKit::HTTPClient).not_to(have_received(:get)) }
      it { expect(rate_response.error).to(be_a(FreightKit::InvalidCredentialsError)) }
    end

    context 'when SEFL serves neither point' do
      let(:submit) { { errorMessage: 'At least one point must be directly serviced by SEFL.' } }

      it { expect(rate_response.error).to(be_a(FreightKit::UnserviceableError)) }
      it { expect(rate_response.error.message).to(eq('At least one point must be directly serviced')) }
    end
  end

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
      rand(1..9).times.map do
        FreightKit::Package.new(
          rand(1..9999) * 16,
          { length: rand(1..95), width: rand(1..95), height: rand(1..95) },
          %i[box pallet].sample,
          units: :imperial,
          quantity: 1,
          description: Faker::Lorem.words.join(' ')
        )
      end
    end
    let(:shipment) { FreightKit::Shipment.new(accessorials:, destination:, origin:, packages:) }

    let(:result) { carrier.__send__(:build_rate_request, shipment:) }
    let(:body) { URI.decode_www_form(result[:body]).to_h }

    it { expect(body['allowSpot']).to(eq('N')) }
    it { expect(body['CustomerAccount']).to(eq(credentials.account)) }
    it { expect(body['CustomerCity']).to(eq(customer_location.city)) }
    it { expect(body['CustomerName']).to(eq(customer_location.contact.company_name)) }
    it { expect(body['CustomerState']).to(eq(customer_location.province)) }
    it { expect(body['CustomerStreet']).to(eq(customer_location.address1)) }
    it { expect(body['CustomerZip']).to(eq(customer_location.postal_code)) }
    it { expect(body['Description']).to(eq(shipment.packages.map(&:description).join(', '))) }
    it { expect(body['DestCountry']).to(eq('U')) }
    it { expect(body['DestinationCity']).to(eq(destination.city)) }
    it { expect(body['DestinationState']).to(eq(destination.province)) }
    it { expect(body['DestinationZip']).to(eq(destination.postal_code)) }
    it { expect(body['DimsOption']).to(eq('I')) }
    it { expect(body['EmailAddress']).to(eq(customer_location.contact.email)) }
    it { expect(body['Option']).to(eq('T')) }
    it { expect(body['OrigCountry']).to(eq('U')) }
    it { expect(body['OriginCity']).to(eq(shipment.origin.city)) }
    it { expect(body['OriginState']).to(eq(shipment.origin.province)) }
    it { expect(body['OriginZip']).to(eq(shipment.origin.postal_code)) }
    it { expect(body['PickupDay']).to(eq(Date.current.strftime('%_d'))) }
    it { expect(body['PickupMonth']).to(eq(Date.current.strftime('%_m'))) }
    it { expect(body['PickupYear']).to(eq(Date.current.strftime('%Y'))) }
    it { expect(body['rateXML']).to(eq('Y')) }
    it { expect(body['returnX']).to(eq('Y')) }
    it { expect(body['Terms']).to(eq('P')) }

    it { expect(body).not_to(have_key('accessorial')) }

    context 'when longest_dimension >= 96' do
      let(:packages) do
        rand(1..9).times.map do
          FreightKit::Package.new(
            rand(1..9999) * 16,
            { length: rand(96..199), width: rand(1..199), height: rand(1..199) },
            %i[box pallet].sample,
            units: :imperial,
            quantity: 1,
            description: Faker::Lorem.words.join(' ')
          )
        end
      end

      it { expect(body['accessorial']).to(eq('on')) }
      it { expect(body['chkOD']).to(eq('on')) }
    end

    context 'when longest_dimension >= 120' do
      let(:packages) do
        rand(1..9).times.map do
          FreightKit::Package.new(
            rand(1..9999) * 16,
            { length: rand(120..199), width: rand(120..199), height: rand(120..199) },
            %i[box pallet].sample,
            units: :imperial,
            quantity: 1,
            description: Faker::Lorem.words.join(' ')
          )
        end
      end

      it { expect(body['accessorial']).to(eq('on')) }
      it { expect(body['allowSpot']).to(eq('Y')) }
      it { expect(body['chkOD']).to(eq('on')) }
    end

    context 'when shipment.accessorials.any?' do
      let(:accessorial) { described_class.mappable_accessorials.keys.sample }
      let(:accessorials) { [accessorial] }

      it { expect(body['accessorial']).to(eq('on')) }
      it { expect(body[described_class.mappable_accessorials[accessorial]]).to(eq('on')) }
    end
  end
end
