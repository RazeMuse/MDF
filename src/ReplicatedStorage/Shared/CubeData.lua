-- ReplicatedStorage/Shared/CubeData.lua
-- Single source of truth for all cube data (display and game logic)

local CubeData = {}

-- Cube definitions ordered by progression
CubeData.Cubes = {
	{
		id = "BitCube",
		displayName = "Bit Cube",
		order = 1,
		capacity = 100,
		price = 100,
		scale = 1.5,
		devProductId = 3520551335,
		imageId = "rbxassetid://128715804268631",
	},
	{
		id = "ByteCube",
		displayName = "Byte Cube",
		order = 2,
		capacity = 500,
		price = 1000,
		scale = 1.75,
		devProductId = 3520551548,
		imageId = "rbxassetid://95220558620480",
	},
	{
		id = "PacketCube",
		displayName = "Packet Cube",
		order = 3,
		capacity = 1000,
		price = 5000,
		scale = 1.75,
		devProductId = 3520551825,
		imageId = "rbxassetid://91982649400044",
	},
	{
		id = "CacheCube",
		displayName = "Cache Cube",
		order = 4,
		capacity = 5000,
		price = 25000,
		scale = 2,
		devProductId = 3520552237,
		imageId = "rbxassetid://111871448581218",
	},
	{
		id = "ArrayCube",
		displayName = "Array Cube",
		order = 5,
		capacity = 10000,
		price = 100000,
		scale = 2,
		devProductId = 3520553033,
		imageId = "rbxassetid://118238853173807",
	},
	{
		id = "VectorCube",
		displayName = "Vector Cube",
		order = 6,
		capacity = 25000,
		price = 1000000,
		scale = 2.25,
		devProductId = 3520553303,
		imageId = "rbxassetid://99167497900245",
	},
	{
		id = "TensorCube",
		displayName = "Tensor Cube",
		order = 7,
		capacity = 100000,
		price = 5000000,
		scale = 2.25,
		devProductId = 3520554372,
		imageId = "rbxassetid://131660124587436",
	},
	{
		id = "MatrixCube",
		displayName = "Matrix Cube",
		order = 8,
		capacity = 1000000,
		price = 25000000,
		scale = 2.5,
		devProductId = 3520554746,
		imageId = "rbxassetid://128541234685271",
	},
	{
		id = "CoreCube",
		displayName = "Core Cube",
		order = 9,
		capacity = 10000000,
		price = 100000000,
		scale = 2.5,
		devProductId = 3520554939,
		imageId = "rbxassetid://96823581012689",
	},
	{
		id = "ClusterCube",
		displayName = "Cluster Cube",
		order = 10,
		capacity = 100000000,
		price = 250000000,
		scale = 2.75,
		devProductId = 3520555130,
		imageId = "rbxassetid://103771318606586",
	},
	{
		id = "NexusCube",
		displayName = "Nexus Cube",
		order = 11,
		capacity = 1000000000,
		price = 1000000000,
		scale = 2.75,
		devProductId = 3520555310,
		imageId = "rbxassetid://110403272472981",
	},
	{
		id = "QuantumCube",
		displayName = "Quantum Cube",
		order = 12,
		capacity = 10000000000,
		price = 5000000000,
		scale = 3,
		devProductId = 3520555477,
		imageId = "rbxassetid://115504145478506",
	},
	{
		id = "SingularityCube",
		displayName = "Singularity Cube",
		order = 13,
		capacity = 100000000000,
		price = 25000000000,
		scale = 3,
		devProductId = 3520555848,
		imageId = "rbxassetid://70702637372570",
	},
	{
		id = "InfinityCube",
		displayName = "Infinity Cube",
		order = 14,
		capacity = 1000000000000,
		price = 100000000000,
		scale = 3.25,
		devProductId = 3520556085,
		imageId = "rbxassetid://88046764267518",
	},
	{
		id = "StreamCube",
		displayName = "Stream Cube",
		order = 15,
		capacity = 10000000000000,
		price = 500000000000,
		scale = 2.5,
		devProductId = 3520557598,
		imageId = "rbxassetid://139722595015275",
	},
	{
		id = "NodeCube",
		displayName = "Node Cube",
		order = 16,
		capacity = 100000000000000,
		price = 1000000000000,
		scale = 2.5,
		devProductId = 3520557836,
		imageId = "rbxassetid://93496543486726",
	},
}

-- Helper: Get cube by id
function CubeData.GetById(cubeId)
	for _, cube in ipairs(CubeData.Cubes) do
		if cube.id == cubeId then
			return cube
		end
	end
	return nil
end

-- Helper: Get all cubes sorted by order
function CubeData.GetAllSorted()
	local sorted = {}
	for _, cube in ipairs(CubeData.Cubes) do
		table.insert(sorted, cube)
	end
	table.sort(sorted, function(a, b)
		return a.order < b.order
	end)
	return sorted
end

return CubeData
