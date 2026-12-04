module FreightKit
  # Represents the response to calls:
  #   - {FreightKit::Carrier#bol}
  #   - {FreightKit::Carrier#invoice}, as an {InvoiceResponse}
  #   - {FreightKit::Carrier#pod}
  #   - {FreightKit::Carrier#scanned_bol}
  #
  # A carrier may return a document as several files, such as one image per page, so {#parts} lists them in order.
  # Callers merge the parts themselves. {#content_type} and {#data} are the first part.
  #
  # @attribute content_type
  #   @return [String] The HTTP `Content-Type` of the first part.
  #
  # @attribute data
  #   @return [String] Raw data of the first part.
  #
  # @attribute parts
  #   @return [Array<Part>] Every part of the document in order, or empty without data.
  class DocumentResponse < Response
    # One file of a document, such as a page image or a PDF.
    Part = Data.define(:content_type, :data)

    attr_writer :content_type, :data, :parts

    def content_type = @content_type || @parts&.first&.content_type
    def data = @data || @parts&.first&.data
    def parts = @parts || (data.nil? ? [] : [Part.new(content_type:, data:)])
  end
end
