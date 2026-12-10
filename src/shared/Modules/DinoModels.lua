--!strict
--[[
	DinoModels
	The 3D model of each dinosaur species, shared by the server (cage visuals, the
	dinosaur held in the hand) and the client (cage animation).

	Models live in ReplicatedStorage.Assets.Dinosaurs.<DinosaurID> (built in Studio; the
	Assets folder is kept by Rojo, see default.project.json). Each model:
	  - has its pivot at the feet, centred, facing −Z (head towards −Z);
	  - has its body parts named Body, Head, Tail, LeftLeg, RightLeg, Arms (bipeds) or
	    Body, Head, Tail, FrontLeftLeg, FrontRightLeg, BackLeftLeg, BackRightLeg
	    (quadrupeds); Body is the PrimaryPart. The cage animation moves these by name.
	Without a model for a species, callers fall back to a coloured block.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local DinoModels = {}

--- Length (studs, head to tail) of each species when standing in the cage.
DinoModels.CageLength = {
	TREX = 7,
	VELOCIRAPTOR = 5.5,
	TRICERATOPS = 7,
	SPINOSAURUS = 8.5,
	STEGOSAURUS = 7,
	PARASAUROLOPHUS = 6.5,
	DILOPHOSAURUS = 6,
	PACHYCEPHALOSAURUS = 5.5,
	PROTOCERATOPS = 5.5,
	OVIRAPTOR = 5,
	CARNOTAURUS = 7,
	PACHYRHINOSAURUS = 6.5,
	TROODON = 5,
	NANUQSAURUS = 7.5,
	ANKYLOSAURUS = 6.5,
	PTERANODON = 6,
	BRACHIOSAURUS = 9.5,
	KENTROSAURUS = 6.5,
	ALLOSAURUS = 7.5,
	THERIZINOSAURUS = 7,
	GIGANOTOSAURUS = 9,
	IGUANODON = 6,
	MAIASAURA = 6,
	GALLIMIMUS = 5.5,
	OURANOSAURUS = 6.5,
	EDMONTOSAURUS = 7,
	CRYOLOPHOSAURUS = 7,
	MOSASAURUS = 9.5,
} :: { [string]: number }

--- The source model of a species, or nil.
function DinoModels.get(dinosaurID: string): Model?
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local folder = assets and assets:FindFirstChild("Dinosaurs")
	local model = folder and folder:FindFirstChild(dinosaurID)
	if model and model:IsA("Model") then
		return model
	end
	return nil
end

--- A copy of the species model, `length` studs long (its longest horizontal side),
--- anchored, without collisions or touch/query, pivot at the feet. Nil if there is no model.
function DinoModels.clone(dinosaurID: string, length: number): Model?
	local source = DinoModels.get(dinosaurID)
	if not source then
		return nil
	end
	local model = source:Clone()
	local _, size = model:GetBoundingBox()
	local longest = math.max(size.X, size.Z)
	if longest > 0 then
		model:ScaleTo(model:GetScale() * length / longest)
	end
	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") then
			part.Anchored = true
			part.CanCollide = false
			part.CanTouch = false
			part.CanQuery = false
		end
	end
	return model
end

return DinoModels
