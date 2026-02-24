from setuptools import setup, find_packages

package_name = "robot_orchestrator_v03"

setup(
    name=package_name,
    version="0.3.0",
    packages=find_packages(exclude=["test"]),
    data_files=[
        ("share/ament_index/resource_index/packages", ["resource/" + package_name]),
        ("share/" + package_name, ["package.xml"]),
    ],
    install_requires=["setuptools"],
    zip_safe=True,
    maintainer="unknown",
    maintainer_email="unknown@example.com",
    description="v0.3 orchestrator with policy slot + metrics pipeline.",
    license="Apache-2.0",
    entry_points={
        "console_scripts": [
            "regression_v03 = robot_orchestrator_v03.cli:main",
        ],
    },
)
