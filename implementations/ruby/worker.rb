# frozen_string_literal: true
require_relative "portable"
$stdout.sync = true
$stdin.each_line do |line|
  request = Portable.decode(JSON.parse(line, symbolize_names: true))
  puts JSON.generate(Portable.run(request))
rescue StandardError, NotImplementedError => e
  puts JSON.generate(error: e.message)
end
