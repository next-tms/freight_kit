module FreightKit
  # Represents the response to calls:
  #   - {FreightKit::Carrier#bol}
  #   - {FreightKit::Carrier#invoice}, as an {InvoiceResponse}
  #   - {FreightKit::Carrier#pod}
  #   - {FreightKit::Carrier#scanned_bol}
  #
  # @attribute parts
  #   @return [Array<Part>] The document's files in order, such as one image per page, for callers to merge.
  class DocumentResponse < Response
    # One file of a document, such as a page image or a PDF. Takes `data` or `data_base64`, and derives the other.
    class Part
      # @param content_type [String, nil] The HTTP `Content-Type`, detected from the data when nil.
      # @param data [String, nil] Raw file data.
      # @param data_base64 [String, nil] The data in Base64, which may have line breaks.
      def initialize(content_type: nil, data: nil, data_base64: nil)
        raise ArgumentError, 'data or data_base64 is required' if data.nil? && data_base64.nil?

        @content_type = content_type
        @data = data
        @data_base64 = data_base64&.gsub(/\s/, '')
      end

      def ==(other) = other.is_a?(Part) && content_type == other.content_type && data == other.data

      # @return [String, nil]
      def content_type = @content_type ||= MimeMagic.by_magic(data)&.type

      # @return [String] Raw file data.
      def data = @data ||= Base64.strict_decode64(@data_base64)

      # @return [String] The data in strict Base64.
      def data_base64 = @data_base64 ||= Base64.strict_encode64(@data)
    end

    attr_writer :parts

    def parts = @parts || []
  end
end
