// SPDX-License-Identifier: GPL-2.0-only
/*
 * axp8191_shutdown_fix.c - Power-off handler for the X-Powers AXP8191
 * (AXP318W) PMIC on the Orange Pi 4 Pro.
 *
 * The Allwinner BSP axp2101 driver registers a legacy pm_power_off callback
 * for every supported PMIC variant. That callback writes 0x80 to register
 * 0x32, which is the AXP20X/AXP22X power-off control register but controls
 * CLDO4 voltage on the AXP8191/AXP318W. The real AXP8191/AXP318W power-down
 * control is bit 7 of register 0x55. This module registers a high-priority
 * sys-off handler that sets that bit and stops the notifier chain before
 * the wrong legacy callback runs.
 *
 * UEFI boots also register the EFI power-off handler at
 * SYS_OFF_PRIO_FIRMWARE + 1, and PSCI hibernate may use +2. The module uses
 * SYS_OFF_PRIO_FIRMWARE + 3 so registration does not fail with -EBUSY and
 * the AXP8191 handler runs before those firmware handlers.
 *
 * Hardware reference: Orange Pi 4 Pro schematic package published by
 * Orange Pi on 2025-10-08:
 * https://drive.google.com/drive/folders/1eb7S3xMriPHYjE6dfLSS5q-cSjVXvbQw
 */

#include <linux/i2c.h>
#include <linux/module.h>
#include <linux/moduleparam.h>
#include <linux/reboot.h>

// Configurable hardware settings for the Orange Pi 4 Pro PMIC.
static int i2c_bus_number = 1;
module_param(i2c_bus_number, int, 0444);
MODULE_PARM_DESC(i2c_bus_number, "I2C bus number that carries the AXP8191 PMIC (default: 1)");

static unsigned short pmic_i2c_address = 0x36;
module_param(pmic_i2c_address, ushort, 0444);
MODULE_PARM_DESC(pmic_i2c_address, "7-bit I2C address of the AXP8191 PMIC (default: 0x36)");

static unsigned char shutdown_control_register = 0x55;
module_param(shutdown_control_register, byte, 0444);
MODULE_PARM_DESC(shutdown_control_register, "AXP8191 power-down control register (default: 0x55)");

static unsigned char shutdown_control_bit_mask = 0x80;
module_param(shutdown_control_bit_mask, byte, 0444);
MODULE_PARM_DESC(shutdown_control_bit_mask, "AXP8191 power-down control bit mask (default: 0x80)");

// Priority above EFI power-off (+1) and PSCI hibernate (+2) handlers.
#define AXP8191_SHUTDOWN_PRIORITY (SYS_OFF_PRIO_FIRMWARE + 3)

// Runtime state shared between the sys-off callback and module lifetime.
struct axp8191_shutdown_context {
	struct i2c_adapter *i2c_adapter;
	unsigned short pmic_i2c_address;
	unsigned char shutdown_control_register;
	unsigned char shutdown_control_bit_mask;
};

// Module-owned runtime state and the registered sys-off handler reference.
static struct axp8191_shutdown_context shutdown_context;
static struct sys_off_handler *registered_shutdown_handler;

/*
 * Read one PMIC register with a two-message I2C transaction.
 * Returns 0 when both the register address and data byte transfers succeeded,
 * or a negative error code when the transaction failed.
 */
static int axp8191_read_register(
	struct axp8191_shutdown_context *context,
	unsigned char register_address,
	unsigned char *register_value
)
{
	unsigned char address_byte = register_address;
	struct i2c_msg read_messages[2] = {
		{
			.addr = context->pmic_i2c_address,
			.flags = 0,
			.len = 1,
			.buf = &address_byte,
		},
		{
			.addr = context->pmic_i2c_address,
			.flags = I2C_M_RD,
			.len = 1,
			.buf = register_value,
		},
	};
	int transfer_result = i2c_transfer(context->i2c_adapter, read_messages, 2);

	if (transfer_result == 2) {
		return 0;  // Both address write and data read messages completed.
	} else {
		return transfer_result < 0 ? transfer_result : -EIO;  // Return I2C error or short transfer error.
	}
}

/*
 * Write one PMIC register with a two-byte [register, value] I2C message.
 * Returns 0 when the write message completed, or a negative error code.
 */
static int axp8191_write_register(
	struct axp8191_shutdown_context *context,
	unsigned char register_address,
	unsigned char register_value
)
{
	unsigned char write_bytes[2] = { register_address, register_value };
	struct i2c_msg write_message = {
		.addr = context->pmic_i2c_address,
		.flags = 0,
		.len = 2,
		.buf = write_bytes,
	};
	int transfer_result = i2c_transfer(context->i2c_adapter, &write_message, 1);

	if (transfer_result == 1) {
		return 0;  // One write message completed.
	} else {
		return transfer_result < 0 ? transfer_result : -EIO;  // Return I2C error or short transfer error.
	}
}

/*
 * Set the AXP8191 shutdown bit so the PMIC removes all board power.
 * Returns NOTIFY_STOP after a successful PMIC write so the buggy legacy
 * pm_power_off callback cannot run, or NOTIFY_DONE on I2C failure.
 */
static int axp8191_shutdown_handler(struct sys_off_data *sys_off_data)
{
	struct axp8191_shutdown_context *context = sys_off_data->cb_data;
	unsigned char current_register_value = 0;
	int read_result;
	int write_result;

	pr_emerg("axp8191_shutdown_fix: Setting AXP8191 shutdown bit (reg 0x%02x mask 0x%02x)\n",
		 context->shutdown_control_register,
		 context->shutdown_control_bit_mask);

	read_result = axp8191_read_register(
		context,
		context->shutdown_control_register,
		&current_register_value
	);
	if (read_result != 0) {
		pr_emerg("axp8191_shutdown_fix: Failed to read register 0x%02x: %d\n",
			 context->shutdown_control_register,
			 read_result);
		return NOTIFY_DONE;  // Let the next power-off handler run when the read failed.
	} else {
		// The read succeeded; continue with the read-modify-write sequence.
	}

	write_result = axp8191_write_register(
		context,
		context->shutdown_control_register,
		current_register_value | context->shutdown_control_bit_mask
	);
	if (write_result != 0) {
		pr_emerg("axp8191_shutdown_fix: Failed to write register 0x%02x: %d\n",
			 context->shutdown_control_register,
			 write_result);
		return NOTIFY_DONE;  // Let the next power-off handler run when the write failed.
	} else {
		pr_emerg("axp8191_shutdown_fix: AXP8191 shutdown bit set (0x%02x -> 0x%02x)\n",
			 current_register_value,
			 current_register_value | context->shutdown_control_bit_mask);
		return NOTIFY_STOP;  // The PMIC is now powering off; skip the buggy legacy callback.
	}
}

/*
 * Resolve the PMIC I2C bus and install the high-priority power-off handler.
 * Returns 0 on success or a negative error code when setup fails.
 */
static int __init axp8191_shutdown_fix_init(void)
{
	int registration_result;

	shutdown_context.pmic_i2c_address = pmic_i2c_address;
	shutdown_context.shutdown_control_register = shutdown_control_register;
	shutdown_context.shutdown_control_bit_mask = shutdown_control_bit_mask;
	shutdown_context.i2c_adapter = i2c_get_adapter(i2c_bus_number);
	if (shutdown_context.i2c_adapter == NULL) {
		pr_err("axp8191_shutdown_fix: I2C adapter %d was not found\n", i2c_bus_number);
		return -ENODEV;  // Fail load because the PMIC bus cannot be reached.
	} else {
		// Keep the adapter reference for the module lifetime.
	}

	registered_shutdown_handler = register_sys_off_handler(
		SYS_OFF_MODE_POWER_OFF,
		AXP8191_SHUTDOWN_PRIORITY,
		axp8191_shutdown_handler,
		&shutdown_context
	);
	if (IS_ERR(registered_shutdown_handler)) {
		registration_result = PTR_ERR(registered_shutdown_handler);
		registered_shutdown_handler = NULL;
		i2c_put_adapter(shutdown_context.i2c_adapter);
		shutdown_context.i2c_adapter = NULL;
		pr_err("axp8191_shutdown_fix: Failed to register power-off handler: %d\n",
		       registration_result);
		return registration_result;  // Propagate the registration failure to modprobe.
	} else {
		pr_info("axp8191_shutdown_fix: Registered AXP8191 power-off handler on i2c-%d address 0x%02x\n",
			i2c_bus_number,
			pmic_i2c_address);
		return 0;  // Module loaded and power-off handler is active.
	}
}

/*
 * Remove the power-off handler and release the I2C adapter reference.
 */
static void __exit axp8191_shutdown_fix_exit(void)
{
	if (registered_shutdown_handler != NULL) {
		unregister_sys_off_handler(registered_shutdown_handler);
		registered_shutdown_handler = NULL;
	} else {
		// No handler was registered during failed load; nothing to remove.
	}

	if (shutdown_context.i2c_adapter != NULL) {
		i2c_put_adapter(shutdown_context.i2c_adapter);
		shutdown_context.i2c_adapter = NULL;
	} else {
		// No adapter reference is held; nothing to release.
	}
}

module_init(axp8191_shutdown_fix_init);
module_exit(axp8191_shutdown_fix_exit);

MODULE_LICENSE("GPL");
MODULE_AUTHOR("archerallstars");
MODULE_DESCRIPTION("Power-off fix for the AXP8191/AXP318W PMIC on the Orange Pi 4 Pro");
MODULE_VERSION("1.0.0");
