# Refuses a pubspec that pub.dev would reject: `publish_to: none` or a path
# dependency. The dry-run and publish jobs of publish.yml share this check so
# the two paths cannot drift.
require "yaml"

path = ARGV.fetch(0)
spec = YAML.safe_load(File.read(path))
deps = (spec["dependencies"] || {}).values
exit 0 unless spec["publish_to"] == "none" || deps.any? { |d| d.is_a?(Hash) && d.key?("path") }
puts "::error file=#{path}::Remove publish_to: none and replace path dependencies with hosted versions before publishing"
exit 1
