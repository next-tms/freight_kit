require 'bundler/setup'
Bundler.setup

require 'factory_bot'
require 'faker'

require 'freight_kit'

Dir[File.join(__dir__, 'support/**/*.rb')].each { |file| require file }

FactoryBot.find_definitions

RSpec.configure { |config| config.include(FactoryBot::Syntax::Methods) }
