from setuptools import setup

package_name = 'minloop_py'

setup(
    name=package_name,
    version='0.0.0',
    packages=[package_name],
    data_files=[
        ('share/ament_index/resource_index/packages', ['resource/' + package_name]),
        ('share/' + package_name, ['package.xml']),
    ],
    install_requires=['setuptools'],
    zip_safe=True,
    maintainer='root',
    maintainer_email='root@localhost',
    description='ROS2 minimal python nodes (day2 commander)',
    license='Apache-2.0',
    tests_require=['pytest'],
    entry_points={
        'console_scripts': [
            'heartbeat_watch = minloop_py.heartbeat_watch:main',
            'robot_commander = minloop_py.robot_commander:main',
        ],
    },
)
