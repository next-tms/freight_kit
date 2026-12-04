require 'spec_helper'

describe FreightKit::DocumentResponse::Part do
  subject(:part) { described_class.new(content_type: 'image/png', data: 'PNG') }

  it { expect(part).to(eq(described_class.new(content_type: 'image/png', data: 'PNG'))) }
  it { expect(part).to(be_frozen) }
  it { expect(part).to(have_attributes(content_type: 'image/png', data: 'PNG')) }
  it { expect { described_class.new(content_type: 'image/png') }.to(raise_error(ArgumentError)) }
end
