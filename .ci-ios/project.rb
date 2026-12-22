require 'xcodeproj'
p = Xcodeproj::Project.new('.ci-ios/Shots.xcodeproj')
t = p.new_target(:ui_test_bundle, 'Shots', :ios, '16.4')
t.add_file_references([p.new_file('../.ci-ios/Shots.swift')])
t.build_configurations.each do |c|
  c.build_settings.merge!('PRODUCT_BUNDLE_IDENTIFIER' => 'ci.shots', 'GENERATE_INFOPLIST_FILE' => 'YES',
    'SWIFT_VERSION' => '5.0', 'CODE_SIGN_IDENTITY' => '-', 'TARGETED_DEVICE_FAMILY' => '1')
end
p.save
s = Xcodeproj::XCScheme.new
s.add_build_target(t)
s.add_test_target(t)
s.save_as(p.path, 'Shots')
