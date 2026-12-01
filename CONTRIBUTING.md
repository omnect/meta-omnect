# Pull requests and release notes

A pull request is squash merged: its title becomes the commit subject and its description the commit body. The release notes of omnect-os are created from these commits:

- The title must be a [conventional commit](https://www.conventionalcommits.org/) subject, e.g. `fix(wifi-commissioning-service): ...`. CI checks it. The notes list each title as one line, in a section per type. A title that is not conventional is left out of the notes.
- The title is the line in the notes. Write what a customer notices, not only what changed in the layer. E.g. "remove `wget` from the image", not "clean up the packages". This also applies to a `refactor` or `chore`: if a customer notices it, the title says what the customer notices.
- A breaking change gets a `!` after the type or scope, e.g. `feat(kernel)!: ...`, and a `BREAKING CHANGE: ...` paragraph in the description. The notes add the first paragraph of it to the line in the section "BREAKING CHANGE", so write it as one paragraph that says what fails and what the customer must do.
- A change the customer notices but needs no action gets a paragraph that starts with `NOTE:` in the description. The reviewer of the release notes sees it and writes it into the notes.

The reader of the notes is a customer: the customer manages devices through the omnect cloud and runs own workloads as IoT Edge modules.

- **BREAKING CHANGE:** something of the customer can fail after the update, or the customer must act before or after it.
- **NOTE:** the customer notices a change but does not need to act, e.g. an update that also updates the boot loader.

The customer touches the OS at these points:

- the Unix socket APIs of omnect-device-service and wifi-commissioning-service
- IoT Edge: the versions and the configuration of aziot, iotedge and moby, and what a module gets from the host (devices, mounts, network)
- device management: the reported properties and direct methods of omnect-device-service, provisioning (DPS, TPM, certificates), and the ADU update path (compatibility id, boot loader update, from which releases an update works)
- the CA certificates of the OS, e.g. moby uses them to pull images from the registry of the customer
- the kernel: its version, and the kernel modules and configuration that edge modules use, e.g. USB serial, CAN, GPIO
- network: NetworkManager, the modem, Wi-Fi, the firewall and open ports
- `/data`, the factory reset and the partition sizes
- the local access: omnect-ui and SSH

A change that only the OS itself sees is not a breaking change. The commands of the host shell are no contract: customers can log in with SSH, but modules have their own tools in their container. So a removed command of the host shell gets a `NOTE:`, not a breaking change. A removed CA certificate can make an image pull of the customer fail: name the removed certificates in the title, not only further down in the description.
