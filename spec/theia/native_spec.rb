# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Theia::Native do
  it 'loads the native extension with the same version as the gem' do
    expect(described_class.version).to eq(Theia::VERSION)
  end
end
