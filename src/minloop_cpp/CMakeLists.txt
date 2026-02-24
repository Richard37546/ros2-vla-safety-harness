cmake_minimum_required(VERSION 3.8)
project(minloop_cpp)

if(CMAKE_COMPILER_IS_GNUCXX OR CMAKE_CXX_COMPILER_ID MATCHES "Clang")
  add_compile_options(-Wall -Wextra -Wpedantic)
endif()

find_package(ament_cmake REQUIRED)
find_package(rclcpp REQUIRED)
find_package(std_msgs REQUIRED)
find_package(sensor_msgs REQUIRED)
find_package(trajectory_msgs REQUIRED)

add_executable(heartbeat_pub src/heartbeat_pub.cpp)
ament_target_dependencies(heartbeat_pub rclcpp std_msgs)
add_executable(sim_backend src/sim_backend.cpp)
ament_target_dependencies(sim_backend rclcpp sensor_msgs trajectory_msgs)

install(TARGETS
  heartbeat_pub
  sim_backend
  DESTINATION lib/${PROJECT_NAME}
)





if(BUILD_TESTING)
  find_package(ament_lint_auto REQUIRED)
  set(ament_cmake_copyright_FOUND TRUE)
  set(ament_cmake_cpplint_FOUND TRUE)
  ament_lint_auto_find_test_dependencies()
endif()

ament_package()
