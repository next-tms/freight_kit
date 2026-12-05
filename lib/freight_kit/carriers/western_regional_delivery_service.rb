module FreightKit
  module Carriers
    class WesternRegionalDeliveryService < FreightKit::Carrier
      class << self
        def check_mailing_addresses
          [
            Address.new(
              city: 'Fullerton',
              country: Countries.find_by(iso31661_alpha2: 'US'),
              id: '5f1f7d5d-f3e5-4374-abbd-0af6add7c721',
              postal_code: '92831',
              region_abbreviation: 'CA',
              street: '1424 S Raymond Ave'
            )
          ]
        end

        def contacts
          [Contact.new(department: 'Main', id: '5b751746-c141-4fa7-b841-370845f83a96', phone: '+17146832300')]
        end

        def find_shipment_public? = true

        def headquarters
          Address.new(
            city: 'Fullerton',
            country: Countries.find_by(iso31661_alpha2: 'US'),
            id: '28de0284-8f3a-47dd-bb43-badc1942a4ef',
            postal_code: '92831',
            region_abbreviation: 'CA',
            street: '1424 South Raymond Ave'
          )
        end

        def id = '2d9b9c4c-717e-4832-8c14-2c4e56b01ae7'

        def lanes
          country = Countries.find_by(iso31661_alpha2: 'US')
          origin = Territory.new(country:, region_abbreviation: 'CA')

          {
            'CO' => '9709c88e-5019-4bd7-81f4-25a4fc3d0357',
            'ID' => '2da75d3b-7e6c-4f00-b6b1-42b57f1bdbd6',
            'KS' => '9da3069e-ef97-4f96-a6bc-b7be662350ef',
            'MT' => '755ed10f-5dec-426c-8d22-f64dc1565ccd',
            'ND' => '087be435-b4cf-448d-b047-7afd54aa7565',
            'NE' => '6aed2331-66aa-4baa-8e4a-40d3bd2ec989',
            'NM' => '49a7987e-8ef8-43c3-b6fb-d122cc421648',
            'SD' => '75d5539f-f15b-495d-a551-1c79fb91bf39',
            'UT' => 'f6f9fccd-8ce1-43ca-a4a3-36c12d3f309c',
            'WY' => '3eb6baaa-cc92-4aa2-ae5f-40176f09e0a9'
          }.map do |region_abbreviation, id|
            Lane.new(destination: Territory.new(country:, region_abbreviation:), id:, origin:)
          end
        end

        def legal_name = 'South Coast Transportation & Dist. , Inc.'
        def name = 'Western Regional Delivery Service'
        def required_credential_types = %i[website]
        def requirements = %i[credentials]
        def scac = 'WRDS'
        def services = %i[standard]
        def us_dot_number = 1_015_896
        def us_mc_number = 424_156
      end

      API = {
        domain: 'tracking.wrds.com',
        endpoints: { documents: '/zDocImages.aspx', login: '/zLogin.aspx', track: '/zTrack2.aspx' }
      }.freeze
      EVENTS = {
        types: {
          arrived_at_terminal: 'arrived',
          delivered: 'delivered',
          delivery_appointment_scheduled: 'delivery appt made',
          departed: 'departed'
        }
      }.freeze

      # Tracking
      def find_tracking_info(tracking_number)
        cookies = HTTPClient.cookie_jar
        details = search(cookies, fetch(cookies, request_url(:track)), tracking_number)
        return TrackingResponse.new(carrier: self, error: ShipmentNotFoundError.new, tracking_number:) if details.nil?

        parse_tracking_response(tracking_number, details)
      end

      # Documents
      def pod(tracking_number) = document(:pod, tracking_number)
      def scanned_bol(tracking_number) = document(:bol, tracking_number)

      protected

      def dock
        headquarters = self.class.headquarters

        Location.new(city: headquarters.city, country: ActiveUtils::Country.find('USA'), province: headquarters.region_abbreviation)
      end

      def document(type, tracking_number)
        document_response = DocumentResponse.new(request: { tracking_number:, type: })
        cookies = HTTPClient.cookie_jar
        details = search(cookies, log_in(cookies), tracking_number)
        available = details&.at('a[href*="btnImageYes"]').present? && (type == :bol || details.at('#cphMain_lblActDelivery')&.text.present?)
        return document_response.tap { |item| item.error = DocumentNotFoundError.new } unless available

        submit(cookies, details, '__EVENTTARGET' => 'ctl00$cphMain$btnImageYes')
        viewer = fetch(cookies, request_url(:documents))
        count = viewer.at('#cphMain_lblAmount').text.to_i
        return document_response.tap { |item| item.error = DocumentNotFoundError.new } if count < (type == :pod ? 2 : 1)

        (type == :pod ? count - 1 : 0).times { viewer = submit(cookies, viewer, 'ctl00$cphMain$btnNext' => 'Next') }
        document_response.tap { |item| item.parts = [download(cookies, viewer.at('#cphMain_imgImage')['src'])] }
      end

      def download(cookies, path)
        response = request(:get, URI.join(request_url(:login), path).to_s, cookies:)

        DocumentResponse::Part.new(content_type: response.content_type, data: response.body)
      end

      def fetch(cookies, url) = Nokogiri::HTML(request(:get, url, cookies:).body)

      def log_in(cookies)
        credential = fetch_credential(:website)
        page = submit(
          cookies,
          fetch(cookies, request_url(:login)),
          'ctl00$cphMain$btnLogIn' => 'Log In',
          'ctl00$cphMain$txtPassword' => credential.password,
          'ctl00$cphMain$txtUserName' => credential.username
        )
        raise InvalidCredentialsError if page.text.include?('Username or password is invalid.')

        page
      end

      def parse_api_city_state(str)
        return if str.blank?

        Location.new(city: str[..-3].strip.titleize, province: str[-2..].upcase, country: ActiveUtils::Country.find('USA'))
      end

      def parse_api_city_state_zip(str)
        return if str.blank?

        Location.new(
          city: str.split(', ')[0].titleize,
          province: str.split(', ')[1].split[0].upcase,
          postal_code: str.split(', ')[1].split[1],
          country: ActiveUtils::Country.find('USA')
        )
      end

      def parse_api_date(date, location)
        return if date.blank?

        local_date = ::Date.strptime(date, '%m/%d/%Y')
        ::FreightKit::DateTime.new(local_date:, location:)
      end

      def parse_api_date_time(date_time, location)
        return if date_time.blank?

        local_date_time = ::Time.strptime(date_time, '%m/%d/%Y %l:%M:%S %p').to_fs(:db)
        ::FreightKit::DateTime.new(local_date_time:, location:)
      end

      def parse_tracking_response(tracking_number, details)
        destination = parse_api_city_state_zip(details.at('#cphMain_lblConsCSZ')&.text&.squish)
        origin = parse_api_city_state_zip(details.at('#cphMain_lblShipperCSZ')&.text&.squish)
        notes = details.css('#cphMain_grvLogNotes tr').filter_map do |row|
          cells = row.css('td').map { |cell| cell.text.squish }
          cells if cells.size == 2
        end

        shipment_events = notes.filter_map do |date_time, event|
          next if event.downcase.include?('estimated')

          type_code, text = EVENTS[:types].find { |_key, value| event.downcase.include?(value) }
          next if type_code.nil?

          location = unless type_code == :delivery_appointment_scheduled
                       city_state = event.downcase.split(text).last.delete(',')
                       city_state.include?('carrier') ? dock : parse_api_city_state(city_state)
                     end

          ShipmentEvent.new(date_time: parse_api_date_time(date_time, location), location:, type_code:)
        end

        actual_delivery_date = shipment_events.find { |event| event.type_code == :delivered }&.date_time

        # API doesn't provide appointment information on :delivery_appointment_scheduled
        scheduled_delivery_date = if shipment_events.any? { |event| event.type_code == :delivery_appointment_scheduled }
                                    estimate = notes.find { |_date_time, event| event.include?('Estimated Delivery Date') }
                                    parse_api_date(estimate&.first&.split&.first, shipment_events.last.location)
                                  end

        TrackingResponse.new(
          actual_delivery_date:,
          carrier: self,
          destination:,
          origin:,
          response: details.to_html,
          scheduled_delivery_date:,
          # API doesn't provide pickup information
          ship_time: shipment_events.find { |event| event.type_code == :arrived_at_terminal }&.date_time,
          shipment_events:,
          # API events sometimes appear after delivered
          status: actual_delivery_date ? :delivered : shipment_events.last&.type_code,
          tracking_number:
        )
      end

      def request(verb, url, **)
        response = HTTPClient.request(verb, url, proxy_url:, **)
        raise HTTPError.new(body: response.body, code: response.code) unless response.code == 200

        response
      end

      def request_url(action) = "https://#{API[:domain]}#{API.dig(:endpoints, action)}"

      def search(cookies, page, tracking_number)
        results = submit(cookies, page, 'ctl00$cphMain$btnSearchProNumber' => 'Search', 'ctl00$cphMain$txtProNumber' => tracking_number)
        return if results.at('a[href*="grvInvoice"]').nil?

        submit(cookies, results, '__EVENTARGUMENT' => 'Select$0', '__EVENTTARGET' => 'ctl00$cphMain$grvInvoice')
      end

      # Searches the public tracking page, which finds every customer's shipments.
      #
      # @note The details swap pieces and weight, so the weight comes from the results.
      # @see Carrier#search_reference
      def search_reference(reference, **)
        cookies = HTTPClient.cookie_jar
        fields = { 'ctl00$cphMain$btnSearchRefNumber' => 'Search', 'ctl00$cphMain$txtRefNumber' => reference }
        results = submit(cookies, fetch(cookies, request_url(:track)), fields)
        rows = results.css('#cphMain_grvInvoice tr').map { |row| row.css('td').map { |cell| cell.text.squish } }
        rows = rows.select { |cells| cells.size == 9 }

        rows.each_with_index.filter_map do |(_, _, picked_up_on, delivered_on, _, _, _, weight, tracking_number), index|
          next if tracking_number.blank?

          details = submit(cookies, results, '__EVENTARGUMENT' => "Select$#{index}", '__EVENTTARGET' => 'ctl00$cphMain$grvInvoice')

          SearchResult.new(
            delivered_on: delivered_on.presence&.then { |value| ::Date.strptime(value, '%m/%d/%Y') },
            destination: parse_api_city_state_zip(details.at('#cphMain_lblConsCSZ')&.text&.squish),
            origin: parse_api_city_state_zip(details.at('#cphMain_lblShipperCSZ')&.text&.squish),
            picked_up_on: picked_up_on.presence&.then { |value| ::Date.strptime(value, '%m/%d/%Y') },
            references: { bol_number: details.at('#cphMain_lblBLNumber')&.text, po_number: details.at('#cphMain_lblPONumber')&.text },
            tracking_number:,
            weight: (Measured::Weight.new(weight.delete(',').to_d, :pounds) if weight.present?)
          )
        end
      end

      def submit(cookies, page, fields)
        form = page.at('form')
        inputs = form.css('input[name]').reject { |input| ['button', 'image', 'submit'].include?(input['type']) }
        data = inputs.to_h { |input| [input['name'], input['value'].to_s] }.merge(fields)

        Nokogiri::HTML(request(:post, URI.join(request_url(:login), form['action']).to_s, body: data, cookies:).body)
      end
    end
  end
end
