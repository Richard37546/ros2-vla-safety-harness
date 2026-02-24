cmake_minimum_required(VERSION 3.8)
project(hand_skill_server)

find_package(ament_cmake REQUIRED)
find_package(rclcpp REQUIRED)
find_package(rclcpp_action REQUIRED)
find_package(trajectory_msgs REQUIRED)
find_package(hand_skill_interfaces REQUIRED)

add_executable(skill_server src/skill_server.cpp)
ament_target_dependencies(skill_server
  rclcpp rclcpp_action trajectory_msgs hand_skill_interfaces
)

install(TARGETS skill_server DESTINATION lib/${PROJECT_NAME})
install(DIRECTORY config DESTINATION share/${PROJECT_NAME})

ament_package()
