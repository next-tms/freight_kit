module FreightKit
  # A shipment that {Carrier#find_shipment} found at the carrier by one of the references.
  #
  # @attribute delivered_on
  #   @return [Date, nil]
  #
  # @attribute destination
  #   @return [FreightKit::Location, nil]
  #
  # @attribute matched_references
  #   @return [Array<String>] The searched references that found the shipment.
  #
  # @attribute origin
  #   @return [FreightKit::Location, nil]
  #
  # @attribute picked_up_on
  #   @return [Date, nil]
  #
  # @attribute references
  #   @return [Hash{Symbol => Array<String>}] The shipment's references at the carrier, by `Carrier::NUMBERS` label as
  #     the carrier labels them, or `:other` when the carrier's label has no equivalent.
  #
  # @attribute score
  #   @return [Array<Numeric>] How well the shipment matches, compared element by element. Set by {#assess}.
  #
  # @attribute tracking_number
  #   @return [String]
  #
  # @attribute weight
  #   @return [Measured::Weight, nil]
  class SearchResult < Model
    class << self
      # @param value [String]
      # @return [String] The number without a typed label, e.g. "2087007" for "PO# 2087007".
      def unlabel(value) = value.to_s.squish.sub(LABEL_PREFIX, '')
    end

    # How far the carrier's pickup and delivery dates can be from the searched ones. Appointments slip.
    DATE_TOLERANCE = 3.days
    # Labels that people type before numbers, e.g. "PO# "
    LABEL_PREFIX = %r{\A(?:B/?L|BOL|P\.?O\.?|REF|SO)(?:\s*(?:#|NO\.?)\s*|[\s:-]+)}i

    attr_accessor :delivered_on, :destination, :matched_references, :origin, :picked_up_on, :score, :tracking_number, :weight
    attr_reader :references

    # Compares the shipment with the searched data, and sets {#score}.
    #
    # @see Carrier#find_shipment The rules.
    # @param references [Hash{Symbol, nil => Array<String>}] Our references by label, `nil` for unlabeled ones.
    # @param delivered_on [Date, nil]
    # @param destination [FreightKit::Location, nil]
    # @param origin [FreightKit::Location, nil]
    # @param pickup_on [Date, nil]
    # @param weight [Measured::Weight, nil]
    # @return [Boolean] Whether the shipment passes the rules.
    def assess(references:, delivered_on: nil, destination: nil, origin: nil, pickup_on: nil, weight: nil)
      locations = [compare_locations(destination, self.destination), compare_locations(origin, self.origin)]
      dates = [compare_dates(pickup_on, picked_up_on), compare_dates(delivered_on, self.delivered_on)]
      labeled_matches = labeled_matches(references)
      self.score = [labeled_matches, locations.count(true), matched_references.to_a.size, dates.count(true), -weight_difference(weight)]
      return false if locations.include?(false) || dates.include?(false)

      locations.count(true) >= (labeled_matches.positive? ? 1 : 2)
    end

    # @param references [Hash{Symbol => String, Array<String>, nil}] Blank values are left out.
    def references=(references)
      references = references.to_h.transform_values { |values| Array(values).filter_map { |value| value.to_s.squish.presence } }
      @references = references.compact_blank
    end

    protected

    # @return [Boolean, nil] Whether the dates are within {DATE_TOLERANCE}, or `nil` when either is blank.
    def compare_dates(expected, actual)
      return if expected.nil? || actual.nil?

      (actual - expected).abs <= DATE_TOLERANCE.in_days
    end

    # @return [Boolean, nil] Whether the countries and postal codes match, or `nil` when either is blank.
    def compare_locations(expected, actual)
      return if expected.nil? || actual.nil?

      countries = [expected, actual].map { |location| location.country&.code(:alpha2)&.value }
      return false if countries.all? && countries.uniq.size > 1

      postal_codes = [expected, actual].map { |location| postal_code(location) }
      postal_codes.uniq.one? if postal_codes.all?
    end

    # @param references [Hash{Symbol, nil => Array<String>}]
    # @return [Integer] How many of our labeled references the carrier has under the same label.
    def labeled_matches(references)
      references.except(nil).sum do |label, values|
        carrier_values = self.references.to_h.fetch(label, []).map { |value| normalize(value) }
        values.count { |value| carrier_values.include?(normalize(value)) }
      end
    end

    # @return [String] The number without a typed label, punctuation, spaces or leading zeros, e.g. "123" for
    #   "PO# 0123".
    def normalize(value) = self.class.unlabel(value).upcase.delete('^0-9A-Z').sub(/\A0+(?=\d)/, '')

    # @return [String, nil] 5-digit US ZIP Codes, and other postal codes without spaces.
    def postal_code(location)
      value = location.postal_code.to_s.upcase.delete('^0-9A-Z')
      return if value.empty?

      value.match?(/\A\d+\z/) ? value.first(5) : value
    end

    # @return [Float] The difference as a share of the searched weight, and 1 when either is unknown.
    def weight_difference(expected)
      expected_pounds = expected&.convert_to(:pounds)&.value
      return 1.0 if expected_pounds.nil? || expected_pounds.zero? || weight.nil?

      ((weight.convert_to(:pounds).value - expected_pounds).abs / expected_pounds).to_f
    end
  end
end
