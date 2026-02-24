from launch import LaunchDescription
from launch_ros.actions import Node


def generate_launch_description():
    return LaunchDescription([
        Node(
            package='minloop_cpp',
            executable='heartbeat_pub',
            name='heartbeat_pub',
            output='screen',
        ),
        Node(
            package='minloop_py',
            executable='heartbeat_watch',
            name='heartbeat_watch',
            output='screen',
            parameters=[{'target_count': 20}],
        ),
    ])
