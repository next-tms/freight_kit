require 'spec_helper'

describe FreightKit::DocumentResponse do
  let(:image) { described_class::Part.new(content_type: 'image/png', data: 'PNG') }
  let(:pdf) { described_class::Part.new(content_type: 'application/pdf', data: '%PDF') }

  describe '#parts' do
    it { expect(described_class.new(parts: [pdf, image]).parts).to(eq([pdf, image])) }
    it { expect(described_class.new.parts).to(eq([])) }
    it { expect(FreightKit::InvoiceResponse.new.parts).to(eq([])) }
  end
end
